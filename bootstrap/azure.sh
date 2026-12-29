#!/usr/bin/env bash
# One-time Azure setup so GitHub Actions can run Terraform with no stored secrets.
# Creates: a resource group for the shop, a read-only "plan" identity and a write "apply" identity
# that both trust the main branch of one GitHub repository only.
# The apply identity can change the shop resource group and nothing else.
# Safe to run again. Run it in Azure Cloud Shell (Bash).
#
# Usage: bash bootstrap/azure.sh

set -euo pipefail

LOCATION="centralindia"
RG="rg-shop-azure"       # the shop: everything Terraform builds
CICD_RG="rg-shop-cicd"   # the two identities, kept apart so Terraform cannot change them
REPO_OWNER="bikram-singh"
REPO_NAME="azure-to-gcp-migration"

ERR="$(mktemp)"
retry() {
  local n
  for n in 1 2 3 4 5 6; do
    if "$@" >/dev/null 2>"$ERR"; then return 0; fi
    [ "$n" -lt 6 ] && sleep 10
  done
  cat "$ERR"
  return 1
}

SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"
echo "Subscription: $(az account show --query name -o tsv)"

# Repositories created after 15 July 2026 sign their runs with the numeric owner and repository IDs.
read -r OWNER_ID REPO_ID < <(curl -fsSL "https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}" |
  python3 -c 'import json,sys; r=json.load(sys.stdin); print(r["owner"]["id"], r["id"])')
SUBJECT="repo:${REPO_OWNER}@${OWNER_ID}/${REPO_NAME}@${REPO_ID}:ref:refs/heads/main"

echo "1/4 Resource providers (this can take a few minutes)"
for ns in Microsoft.ManagedIdentity Microsoft.Network Microsoft.Compute Microsoft.DBforPostgreSQL Microsoft.Storage; do
  az provider register --namespace "$ns" --wait >/dev/null
  echo "    registered: $ns"
done

echo "2/4 Resource groups"
az group create --name "$RG" --location "$LOCATION" >/dev/null
az group create --name "$CICD_RG" --location "$LOCATION" >/dev/null

echo "3/4 Identities that trust GitHub"
RG_ID="$(az group show --name "$RG" --query id -o tsv)"
declare -A CLIENT_ID
for kind in plan apply; do
  name="gha-shop-${kind}"
  az identity create --name "$name" --resource-group "$CICD_RG" --location "$LOCATION" >/dev/null
  retry az identity federated-credential create --name github-main --identity-name "$name" --resource-group "$CICD_RG" \
    --issuer https://token.actions.githubusercontent.com --subject "$SUBJECT" --audiences api://AzureADTokenExchange
  CLIENT_ID[$kind]="$(az identity show --name "$name" --resource-group "$CICD_RG" --query clientId -o tsv)"
done

echo "4/4 Roles on the shop resource group"
for pair in plan:Reader apply:Contributor; do
  principal="$(az identity show --name "gha-shop-${pair%:*}" --resource-group "$CICD_RG" --query principalId -o tsv)"
  retry az role assignment create --assignee-object-id "$principal" --assignee-principal-type ServicePrincipal \
    --role "${pair#*:}" --scope "$RG_ID"
  echo "    gha-shop-${pair%:*}: ${pair#*:}"
done

echo
echo "BOOTSTRAP COMPLETE"
echo "Trusted: $SUBJECT"
echo "Add these GitHub secrets:"
echo "  AZURE_TENANT_ID        = $TENANT_ID"
echo "  AZURE_SUBSCRIPTION_ID  = $SUBSCRIPTION_ID"
echo "  AZURE_PLAN_CLIENT_ID   = ${CLIENT_ID[plan]}"
echo "  AZURE_APPLY_CLIENT_ID  = ${CLIENT_ID[apply]}"
