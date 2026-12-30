#!/usr/bin/env bash
# Azure side of Google Migrate to Virtual Machines: a custom role with only the permissions Google
# lists, an app registration, and the role assignment. Creates no secret. Safe to run again.
# Run in Azure Cloud Shell as the subscription owner.
set -euo pipefail

APP_NAME="m2vm-shop"
ROLE_NAME="m2vm-shop-migration"
SUB="$(az account show --query id -o tsv)"
TENANT="$(az account show --query tenantId -o tsv)"
SCOPE="/subscriptions/${SUB}"

cat > /tmp/m2vm-role.json <<JSON
{
  "Name": "${ROLE_NAME}",
  "Description": "Minimum permissions for Google Migrate to Virtual Machines",
  "Actions": [
    "Microsoft.Resources/subscriptions/resourceGroups/read",
    "Microsoft.Resources/subscriptions/resourceGroups/write",
    "Microsoft.Resources/subscriptions/resourceGroups/delete",
    "Microsoft.Compute/virtualMachines/read",
    "Microsoft.Compute/virtualMachines/write",
    "Microsoft.Compute/virtualMachines/deallocate/action",
    "Microsoft.Compute/disks/read",
    "Microsoft.Compute/restorePointCollections/read",
    "Microsoft.Compute/restorePointCollections/write",
    "Microsoft.Compute/restorePointCollections/delete",
    "Microsoft.Compute/restorePointCollections/restorePoints/read",
    "Microsoft.Compute/restorePointCollections/restorePoints/write",
    "Microsoft.Compute/restorePointCollections/restorePoints/delete",
    "Microsoft.Compute/restorePointCollections/restorePoints/diskRestorePoints/read",
    "Microsoft.Compute/restorePointCollections/restorePoints/diskRestorePoints/beginGetAccess/action",
    "Microsoft.Compute/restorePointCollections/restorePoints/diskRestorePoints/endGetAccess/action",
    "Microsoft.Compute/snapshots/read",
    "Microsoft.Compute/snapshots/write",
    "Microsoft.Compute/snapshots/delete",
    "Microsoft.Compute/snapshots/beginGetAccess/action",
    "Microsoft.Compute/snapshots/endGetAccess/action"
  ],
  "AssignableScopes": ["${SCOPE}"]
}
JSON

if [ -z "$(az role definition list --name "$ROLE_NAME" --scope "$SCOPE" --query '[0].name' -o tsv)" ]; then
  az role definition create --role-definition @/tmp/m2vm-role.json -o none
  echo "role created"
else
  az role definition update --role-definition @/tmp/m2vm-role.json -o none
  echo "role updated"
fi

APP_ID="$(az ad app list --display-name "$APP_NAME" --query '[0].appId' -o tsv)"
if [ -z "$APP_ID" ]; then
  APP_ID="$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)"
  echo "app registered"
fi
if [ -z "$(az ad sp list --filter "appId eq '${APP_ID}'" --query '[0].id' -o tsv)" ]; then
  az ad sp create --id "$APP_ID" -o none
  echo "service principal created"
fi

# A new role and identity can take a minute to be visible everywhere.
assigned=""
for attempt in 1 2 3 4 5 6 7 8; do
  if az role assignment create --assignee "$APP_ID" --role "$ROLE_NAME" --scope "$SCOPE" -o none 2>/tmp/m2vm.err; then
    assigned=yes
    break
  fi
  sleep 15
done
[ -n "$assigned" ] || { cat /tmp/m2vm.err; exit 1; }

echo
az role definition list --name "$ROLE_NAME" --scope "$SCOPE" --query "[0].permissions[0].actions[?contains(@,'disks/read') || @=='Microsoft.Compute/virtualMachines/write']" -o tsv
echo
echo "READY. Values for the Google Cloud form:"
echo "  Subscription ID: ${SUB}"
echo "  Tenant ID:       ${TENANT}"
echo "  Client ID:       ${APP_ID}"
