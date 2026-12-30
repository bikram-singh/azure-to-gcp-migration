#!/usr/bin/env bash
# Database assessment for Migration Center. Run in Azure Cloud Shell.
# The database is private, so Google's collection script runs on vm-web inside the VNet.
set -euo pipefail

RG=rg-shop-azure
ACC=shoppicsba2b8bcaa7db
BOX=assessment
OUT="$HOME/db-assessment"

read -rsp "Database password (nothing is shown while you paste): " PW; echo
[ -n "$PW" ] || { echo "No password given"; exit 1; }

# This part runs on vm-web.
cat > /tmp/remote.sh <<'REMOTE'
set -euo pipefail
export LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
export PGOPTIONS='-c default_transaction_read_only=on'
apt-get update -qq >/dev/null
apt-get install -y -qq postgresql-client zip unzip >/dev/null
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT; cd "$d"
curl -fsSLo c.zip https://dl.google.com/database-migration-accelerator/classic/releases/latest/db-migration-assessment-collection-scripts-postgres.zip
echo "0d99de28f24641f7616aee649fb75b22b95624c198a3e1113de355b96372e14d  c.zip" | sha256sum -c --quiet || { echo "Google's script differs from the reviewed version. Stopping."; exit 1; }
unzip -q c.zip
rc=0
bash collect-data.sh --collectionUserName shopadmin --collectionUserPass "$DBPASS" \
  --hostName db.shopdemo.internal --port 5432 --databaseService orders --allDbs N > run.log 2>&1 || rc=$?
sed "s|$DBPASS|****|g" run.log | tail -n 15
[ "$rc" -eq 0 ] || exit "$rc"
f=$(ls output/*.zip | head -n 1)
case "$f" in *_ERROR.zip) echo "The collection reported errors."; exit 1;; esac
curl -fsS -X PUT -H 'x-ms-blob-type: BlockBlob' --data-binary @"$f" \
  "https://$ACC.blob.core.windows.net/$BOX/$(basename "$f")?$SAS"
echo "UPLOADED $(basename "$f")"
REMOTE

cleanup() {
  az vm run-command delete -g "$RG" --vm-name vm-web --name assess-db --yes >/dev/null 2>&1 || true
  az storage container delete -n "$BOX" --account-name "$ACC" --auth-mode key >/dev/null 2>&1 || true
  rm -f /tmp/remote.sh
}
trap cleanup EXIT

echo "1/3 Creating a temporary private container"
az storage container create -n "$BOX" --account-name "$ACC" --auth-mode key -o none
SAS=$(az storage container generate-sas -n "$BOX" --account-name "$ACC" --auth-mode key \
  --permissions cw --https-only --expiry "$(date -u -d '+1 hour' +%Y-%m-%dT%H:%MZ)" -o tsv)

echo "2/3 Running the collection on vm-web (3 to 5 minutes)"
az vm run-command create -g "$RG" --vm-name vm-web --name assess-db --location centralindia \
  --script "$(cat /tmp/remote.sh)" --parameters ACC="$ACC" BOX="$BOX" \
  --protected-parameters DBPASS="$PW" SAS="$SAS" -o none
unset PW
az vm run-command show -g "$RG" --vm-name vm-web --name assess-db --instance-view \
  --query "instanceView.[executionState, output, error]" -o tsv

echo "3/3 Downloading the result"
mkdir -p "$OUT"
az storage blob download-batch -d "$OUT" -s "$BOX" --account-name "$ACC" --auth-mode key -o none
ls -l "$OUT"
