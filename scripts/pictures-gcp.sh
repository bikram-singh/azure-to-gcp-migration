#!/usr/bin/env bash
# Copies the product pictures from Azure Blob Storage to Cloud Storage with Storage Transfer Service.
# No key, password or SAS token: Azure trusts a Google service account (workload identity federation).
# Run in Google Cloud Shell, twice:
#   bash pictures-gcp.sh               prepares Google Cloud and prints the ID that Azure must trust
#   bash pictures-gcp.sh <client id>   creates and runs the transfer (ID from pictures-azure.sh)
set -euo pipefail

PROJECT="azure-to-gcp-mig"
BUCKET="${PROJECT}-pictures"
SA="sts-pictures@${PROJECT}.iam.gserviceaccount.com"
ACCOUNT="shoppicsba2b8bcaa7db"
TENANT="762953e4-0bb0-46c8-977f-a8a0ad47a0fb"
JOB="transferJobs/shop-pictures"
API="https://storagetransfer.googleapis.com/v1"

retry() {
  local n
  for n in 1 2 3 4 5 6; do
    if "$@" >/dev/null 2>/tmp/pictures.err; then return 0; fi
    sleep 10
  done
  cat /tmp/pictures.err
  return 1
}
call() {
  curl -sS -H "Authorization: Bearer $(gcloud auth print-access-token)" -H "x-goog-user-project: ${PROJECT}" \
    -H "Content-Type: application/json" "$@"
}

gcloud services enable storagetransfer.googleapis.com storage.googleapis.com iamcredentials.googleapis.com --project "$PROJECT"

if ! gcloud storage buckets describe "gs://${BUCKET}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${BUCKET}" --project "$PROJECT" --location=asia-south1 \
    --uniform-bucket-level-access --public-access-prevention
fi
if ! gcloud iam service-accounts describe "$SA" --project "$PROJECT" >/dev/null 2>&1; then
  gcloud iam service-accounts create sts-pictures --project "$PROJECT" --display-name="Picture transfer from Azure"
fi

# Asking for the service agent also creates it.
AGENT="$(call "${API}/googleServiceAccounts/${PROJECT}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["accountEmail"])')"
retry gcloud iam service-accounts add-iam-policy-binding "$SA" --project "$PROJECT" \
  --member="serviceAccount:${AGENT}" --role=roles/iam.serviceAccountTokenCreator
for role in roles/storage.legacyBucketWriter roles/storage.objectViewer; do
  retry gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" --member="serviceAccount:${SA}" --role="$role"
done
# The web server, once it runs on Google Cloud, reads the pictures.
retry gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" \
  --member="serviceAccount:vm-web@${PROJECT}.iam.gserviceaccount.com" --role=roles/storage.objectViewer

SUBJECT="$(gcloud iam service-accounts describe "$SA" --project "$PROJECT" --format='value(uniqueId)')"
CLIENT="${1:-}"
if [ -z "$CLIENT" ]; then
  echo
  echo "GOOGLE READY. In Azure Cloud Shell run:  bash pictures-azure.sh ${SUBJECT}"
  exit 0
fi

if call "${API}/${JOB}?projectId=${PROJECT}" | grep -q '"error"'; then
  cat > /tmp/job.json <<JSON
{
  "name": "${JOB}",
  "projectId": "${PROJECT}",
  "description": "Product pictures from Azure",
  "status": "ENABLED",
  "serviceAccount": "${SA}",
  "transferSpec": {
    "azureBlobStorageDataSource": {
      "storageAccount": "${ACCOUNT}",
      "container": "pictures",
      "federatedIdentityConfig": { "clientId": "${CLIENT}", "tenantId": "${TENANT}" }
    },
    "gcsDataSink": { "bucketName": "${BUCKET}" }
  }
}
JSON
  out="$(call -X POST "${API}/transferJobs" --data @/tmp/job.json)"
  if grep -q '"error"' <<<"$out"; then echo "$out"; exit 1; fi
  echo "transfer job created"
fi

out="$(call -X POST "${API}/${JOB}:run" --data "{\"projectId\":\"${PROJECT}\"}")"
if grep -q '"error"' <<<"$out"; then echo "$out"; exit 1; fi
echo "transfer started, waiting"
gcloud transfer jobs monitor shop-pictures --project "$PROJECT"
echo
gcloud storage ls -l "gs://${BUCKET}"
