#!/usr/bin/env bash
# Rollback rehearsal: web and app go back to Azure, the database stays on Cloud SQL (over the VPN).
# Run in Google Cloud Shell, from the repository folder, after "az login".
#   bash scripts/rollback-azure.sh prepare   start the Azure servers and point them at Cloud SQL
#   bash scripts/rollback-azure.sh finish    after visitors are back on Google Cloud
# Traffic itself is moved with terraform/gcp-lb/traffic.tf.
set -euo pipefail

P=azure-to-gcp-mig
RG=rg-shop-azure
ZONE=shopdemo.internal
SECRET=shop-db-app-password
HERE="$(cd "$(dirname "$0")" && pwd)"
MODE="${1:?Use: rollback-azure.sh prepare|finish}"
dns() { az network private-dns record-set "$@"; }

az account show --query name -o tsv >/dev/null || { echo "Run: az login --use-device-code"; exit 1; }

if [ "$MODE" = finish ]; then
  echo "1/2 stopping the Azure servers (deallocated, so they are not billed for compute)"
  for vm in vm-web vm-app; do az vm deallocate -g "$RG" -n "$vm"; done
  echo "2/2 restoring the Azure db record, as Terraform expects it"
  FQDN=$(az postgres flexible-server list -g "$RG" --query "[0].fullyQualifiedDomainName" -o tsv)
  dns a delete -g "$RG" -z "$ZONE" -n db --yes
  dns cname create -g "$RG" -z "$ZONE" -n db --ttl 60 -o none
  dns cname set-record -g "$RG" -z "$ZONE" -n db -c "$FQDN" -o none
  echo "REHEARSAL CLEANUP COMPLETE"
  exit 0
fi
[ "$MODE" = prepare ] || { echo "Use: rollback-azure.sh prepare|finish"; exit 1; }

DB=$(gcloud sql instances list --project="$P" --filter='name~^mig-pg-[0-9a-f]+$' --format='value(name)')
DBIP=$(gcloud sql instances describe "$DB" --project="$P" --format='value(ipAddresses[0].ipAddress)')

echo "1/4 starting the Azure servers"
for vm in vm-web vm-app; do az vm start -g "$RG" -n "$vm"; done

echo "2/4 Azure name db.$ZONE now points to Cloud SQL ($DBIP)"
if dns cname show -g "$RG" -z "$ZONE" -n db -o none 2>/dev/null; then
  dns cname delete -g "$RG" -z "$ZONE" -n db --yes
fi
if ! dns a show -g "$RG" -z "$ZONE" -n db -o none 2>/dev/null; then
  dns a create -g "$RG" -z "$ZONE" -n db --ttl 60 -o none
  dns a add-record -g "$RG" -z "$ZONE" -n db -a "$DBIP" -o none
fi

echo "3/4 giving the Azure app server the Cloud SQL password (a few minutes)"
PW=$(gcloud secrets versions access latest --secret="$SECRET" --project="$P")
az vm run-command create -g "$RG" --vm-name vm-app --name switch-db --location centralindia \
  --script "$(cat "$HERE/azure-app-use-cloudsql.ps1")" --protected-parameters Password="$PW" -o none
unset PW
RESULT=$(az vm run-command show -g "$RG" --vm-name vm-app --name switch-db --instance-view \
  --query "instanceView.[executionState, output, error]" -o tsv)
az vm run-command delete -g "$RG" --vm-name vm-app --name switch-db --yes >/dev/null
echo "$RESULT"
case "$RESULT" in *"DBSWITCH: OK"*) ;; *) echo "NOT READY. Send this output. Do not move traffic."; exit 1 ;; esac

echo "4/4 health of the Azure web server as the load balancer sees it"
sleep 30
gcloud compute backend-services get-health mig-azure-web --global --project="$P" | grep -i healthState
echo "AZURE IS READY"
