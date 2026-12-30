#!/usr/bin/env bash
# Azure side of the picture transfer: an app that trusts one Google service account and can only
# read the picture storage. Creates no secret. Run in Azure Cloud Shell:
#   bash pictures-azure.sh <ID printed by pictures-gcp.sh>
set -euo pipefail

SUBJECT="${1:?Usage: bash pictures-azure.sh <ID from pictures-gcp.sh>}"
APP_NAME="sts-pictures"
RG="rg-shop-azure"
ACCOUNT="shoppicsba2b8bcaa7db"

APP_ID="$(az ad app list --display-name "$APP_NAME" --query '[0].appId' -o tsv)"
[ -n "$APP_ID" ] || APP_ID="$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)"
if [ -z "$(az ad sp list --filter "appId eq '${APP_ID}'" --query '[0].id' -o tsv)" ]; then
  az ad sp create --id "$APP_ID" -o none
fi

if [ -z "$(az ad app federated-credential list --id "$APP_ID" --query "[?subject=='${SUBJECT}'].name" -o tsv)" ]; then
  az ad app federated-credential create --id "$APP_ID" -o none --parameters \
    "{\"name\":\"google-storage-transfer\",\"issuer\":\"https://accounts.google.com\",\"subject\":\"${SUBJECT}\",\"audiences\":[\"api://AzureADTokenExchange\"]}"
fi

SCOPE="$(az storage account show -g "$RG" -n "$ACCOUNT" --query id -o tsv)"
assigned=""
for attempt in 1 2 3 4 5 6 7 8; do
  if az role assignment create --assignee "$APP_ID" --role "Storage Blob Data Reader" --scope "$SCOPE" -o none 2>/tmp/pictures.err; then
    assigned=yes
    break
  fi
  sleep 15
done
[ -n "$assigned" ] || { cat /tmp/pictures.err; exit 1; }

echo
echo "AZURE READY. Wait two minutes, then in Google Cloud Shell run:  bash pictures-gcp.sh ${APP_ID}"
