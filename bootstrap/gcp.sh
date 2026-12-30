#!/usr/bin/env bash
# One-time Google Cloud setup so GitHub Actions can run Terraform with no stored keys.
# Creates: a private state bucket, a read-only "plan" identity, a write "apply" identity,
# a Workload Identity pool that trusts one GitHub repository only, a budget alert and
# guardrail policies. Everything is set on this one project. Nothing is changed on the organization.
# Safe to run again. Run it in Google Cloud Shell.
#
# Usage: bash bootstrap/gcp.sh azure-to-gcp-mig [monthly budget in the billing currency]

set -euo pipefail

PROJECT_ID="${1:?Usage: bash bootstrap/gcp.sh azure-to-gcp-mig [monthly-budget]}"
BUDGET="${2:-2000}"
REGION="asia-south1"
GITHUB_REPO="bikram-singh/azure-to-gcp-migration"
GITHUB_OWNER_ID="144786290" # permanent number of the GitHub account, so a renamed or re-created account is not trusted
APPLY_REF="refs/heads/main" # only runs from this branch can change anything
POOL="github"
PROVIDER="github-oidc"
BUCKET="${PROJECT_ID}-tfstate"
PLAN_SA="tf-plan@${PROJECT_ID}.iam.gserviceaccount.com"
APPLY_SA="tf-apply@${PROJECT_ID}.iam.gserviceaccount.com"

# This script only ever works on the migration project, so a typing mistake cannot change another one.
if [ "$PROJECT_ID" != "azure-to-gcp-mig" ]; then
  echo "Stopped: this script only runs for azure-to-gcp-mig."
  exit 1
fi

export CLOUDSDK_CORE_PROJECT="$PROJECT_ID"
PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"

# New service accounts take a few seconds to be visible everywhere, so IAM calls are retried.
retry() {
  local n
  for n in 1 2 3 4 5 6; do
    if "$@" >/dev/null 2>/tmp/bootstrap.err; then return 0; fi
    [ "$n" -lt 6 ] && sleep 10
  done
  cat /tmp/bootstrap.err
  return 1
}

echo "1/7 APIs"
gcloud services enable compute.googleapis.com dns.googleapis.com iam.googleapis.com iamcredentials.googleapis.com \
  sts.googleapis.com cloudresourcemanager.googleapis.com serviceusage.googleapis.com storage.googleapis.com \
  logging.googleapis.com monitoring.googleapis.com iap.googleapis.com billingbudgets.googleapis.com \
  sqladmin.googleapis.com datamigration.googleapis.com servicedirectory.googleapis.com secretmanager.googleapis.com \
  orgpolicy.googleapis.com servicenetworking.googleapis.com

# Google adds a "default" network that allows SSH and RDP from the whole internet. Remove it if nothing uses it.
if gcloud compute networks describe default >/dev/null 2>&1; then
  if [ -z "$(gcloud compute instances list --format='value(name)')" ]; then
    for rule in $(gcloud compute firewall-rules list --filter="network~/default$" --format='value(name)'); do
      gcloud compute firewall-rules delete "$rule" --quiet >/dev/null 2>&1
    done
    gcloud compute networks delete default --quiet >/dev/null 2>&1
    echo "    removed the open default network"
  else
    echo "    kept the default network, because this project has VMs"
  fi
fi

echo "2/7 State bucket"
if ! gcloud storage buckets describe "gs://${BUCKET}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${BUCKET}" --location="$REGION" --uniform-bucket-level-access --public-access-prevention
fi
gcloud storage buckets update "gs://${BUCKET}" --versioning >/dev/null

# Terraform writes an empty state file the first time it uses a new state location. The plan identity
# is read-only and cannot do that, so the empty files are created here. Existing state is never replaced.
for stack in gcp-landing-zone azure-source azure-vpn gcp-lb gcp-database; do
  state="gs://${BUCKET}/${stack}/default.tfstate"
  if gcloud storage objects describe "$state" >/dev/null 2>&1; then
    echo "    state for ${stack}: already there"
  else
    printf '{"version":4,"terraform_version":"1.9.0","serial":1,"lineage":"%s","outputs":{},"resources":[],"check_results":null}\n' \
      "$(cat /proc/sys/kernel/random/uuid)" > /tmp/empty.tfstate
    retry gcloud storage cp /tmp/empty.tfstate "$state" --if-generation-match=0 --content-type=application/json --quiet
    echo "    state for ${stack}: created"
  fi
done

echo "3/7 Terraform identities"
for sa in plan apply; do
  if ! gcloud iam service-accounts describe "tf-${sa}@${PROJECT_ID}.iam.gserviceaccount.com" >/dev/null 2>&1; then
    gcloud iam service-accounts create "tf-${sa}" --display-name="Terraform ${sa} (GitHub Actions)"
  fi
done

retry gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:${PLAN_SA}" --role=roles/viewer --condition=None --quiet
for role in roles/compute.networkAdmin roles/compute.securityAdmin roles/dns.admin roles/iam.serviceAccountAdmin \
  roles/cloudsql.admin roles/servicedirectory.editor roles/compute.loadBalancerAdmin \
  roles/servicenetworking.networksAdmin; do
  retry gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:${APPLY_SA}" --role="$role" --condition=None --quiet
done

# The apply identity can grant or remove only the roles listed here, so it cannot make itself Owner.
# They are the two roles for the VM identities and the roles for the access groups (IAM allows at most 10).
cat > /tmp/iam-condition.yaml <<'YAML'
title: limited-role-grants
description: Can grant or remove only the VM and access group roles
expression: api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/logging.logWriter', 'roles/monitoring.metricWriter', 'roles/compute.instanceAdmin.v1', 'roles/iap.tunnelResourceAccessor', 'roles/cloudsql.admin', 'roles/logging.viewer', 'roles/monitoring.editor', 'roles/compute.viewer', 'roles/cloudsql.viewer', 'roles/monitoring.viewer'])
YAML
retry gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:${APPLY_SA}" \
  --role=roles/resourcemanager.projectIamAdmin --condition-from-file=/tmp/iam-condition.yaml --quiet

# Remove the earlier, narrower binding if it is there.
cat > /tmp/iam-condition-old.yaml <<'YAML'
title: only-logging-and-metrics
description: Can grant or remove only the log writer and metric writer roles
expression: api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/logging.logWriter', 'roles/monitoring.metricWriter'])
YAML
gcloud projects remove-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:${APPLY_SA}" \
  --role=roles/resourcemanager.projectIamAdmin --condition-from-file=/tmp/iam-condition-old.yaml --quiet >/dev/null 2>&1 || true

retry gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" --member="serviceAccount:${PLAN_SA}" --role=roles/storage.objectViewer
retry gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" --member="serviceAccount:${APPLY_SA}" --role=roles/storage.objectAdmin

echo "4/7 Workload Identity Federation for GitHub"
if ! gcloud iam workload-identity-pools describe "$POOL" --location=global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools create "$POOL" --location=global --display-name="GitHub Actions"
fi
action=create-oidc
extra=(--issuer-uri="https://token.actions.githubusercontent.com")
if gcloud iam workload-identity-pools providers describe "$PROVIDER" --location=global --workload-identity-pool="$POOL" >/dev/null 2>&1; then
  action=update-oidc
  extra=()
fi
retry gcloud iam workload-identity-pools providers "$action" "$PROVIDER" --location=global --workload-identity-pool="$POOL" "${extra[@]}" \
  --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref" \
  --attribute-condition="assertion.repository=='${GITHUB_REPO}' && assertion.repository_owner_id=='${GITHUB_OWNER_ID}'"

echo "5/7 Who can use each identity"
pool_path="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL}"
retry gcloud iam service-accounts add-iam-policy-binding "$PLAN_SA" --role=roles/iam.workloadIdentityUser \
  --member="${pool_path}/attribute.repository/${GITHUB_REPO}"
retry gcloud iam service-accounts add-iam-policy-binding "$APPLY_SA" --role=roles/iam.workloadIdentityUser \
  --member="${pool_path}/attribute.ref/${APPLY_REF}"
# An earlier version trusted a GitHub environment. Remove that access if it is there.
gcloud iam service-accounts remove-iam-policy-binding "$APPLY_SA" --role=roles/iam.workloadIdentityUser \
  --member="${pool_path}/attribute.environment/lab-apply" >/dev/null 2>&1 || true

echo "6/7 Budget alert"
billing="$(gcloud billing projects describe "$PROJECT_ID" --format='value(billingAccountName.basename())')"
if gcloud billing budgets list --billing-account="$billing" --format='value(displayName)' 2>/dev/null | grep -qx "$PROJECT_ID"; then
  echo "    already there"
elif gcloud billing budgets create --billing-account="$billing" --display-name="$PROJECT_ID" --budget-amount="$BUDGET" \
  --filter-projects="projects/${PROJECT_ID}" --threshold-rule=percent=0.5 --threshold-rule=percent=0.9 --threshold-rule=percent=1.0 >/dev/null 2>/tmp/bootstrap.err; then
  echo "    created: emails at 50%, 90% and 100% of ${BUDGET}"
else
  echo "    not created (the rest is fine). Reason:"
  cat /tmp/bootstrap.err
fi

echo "7/7 Guardrail policies (this project only)"
skipped=()
set_policy() {
  printf 'name: projects/%s/policies/%s\nspec:\n  rules:\n  - %s\n' "$PROJECT_ID" "$1" "$2" > /tmp/policy.yaml
  if retry gcloud org-policies set-policy /tmp/policy.yaml >/dev/null; then
    echo "    set: $1"
  else
    skipped+=("$1")
    echo "    NOT set: $1"
  fi
}
set_policy compute.vmExternalIpAccess "denyAll: true"
set_policy compute.disableSerialPortAccess "enforce: true"
set_policy iam.disableServiceAccountKeyCreation "enforce: true"
set_policy iam.automaticIamGrantsForDefaultServiceAccounts "enforce: true"
set_policy sql.restrictPublicIp "enforce: true"

echo
if [ "${#skipped[@]}" -gt 0 ]; then
  echo "BOOTSTRAP FINISHED, but ${#skipped[@]} policies were not set. Send this output; do not add roles yourself yet."
else
  echo "BOOTSTRAP COMPLETE"
fi
echo "Add this GitHub secret:  GCP_PROJECT_NUMBER = ${PROJECT_NUMBER}"
