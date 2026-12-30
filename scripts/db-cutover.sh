#!/usr/bin/env bash
# Database cut-over to Cloud SQL. Run in Google Cloud Shell, from the repository folder.
#   bash scripts/db-cutover.sh check    before the window: prepares tools and tests, no cut-over
#   bash scripts/db-cutover.sh run      after vm-app is stopped and the migration job is promoted
#   bash scripts/db-cutover.sh backup   after testing: automated backups and point-in-time recovery
set -euo pipefail

P=azure-to-gcp-mig
Z=asia-south1-a
SECRET=shop-db-app-password
APP_SA="vm-app@${P}.iam.gserviceaccount.com"
HERE="$(cd "$(dirname "$0")" && pwd)"
MODE="${1:?Use: db-cutover.sh check|run|backup}"
gc() { gcloud --project="$P" "$@"; }
on_web() { gc compute ssh vm-web --zone="$Z" --tunnel-through-iap --quiet --command="$1"; }

DB=$(gc sql instances list --filter='name~^mig-pg-[0-9a-f]+$' --format='value(name)')
DBIP=$(gc sql instances describe "$DB" --format='value(ipAddresses[0].ipAddress)')
TYPE=$(gc sql instances describe "$DB" --format='value(instanceType)')
APP=$(gc compute instances describe vm-app --zone="$Z" --format='value(status)')
echo "database=$DB ip=$DBIP type=$TYPE vm-app=$APP"

if [ "$MODE" = check ]; then
  echo "--- psql on vm-web"
  on_web "command -v psql >/dev/null || { sudo apt-get update -qq && sudo apt-get install -y -qq postgresql-client >/dev/null; }; psql --version; pg_isready -h $DBIP"
  echo "--- startup script support on vm-app"
  gc compute instances get-serial-port-output vm-app --zone="$Z" 2>/dev/null \
    | grep -ciE 'GCEMetadataScripts|GCEWindowsAgent|GCEGuestAgent' || echo "NOT FOUND"
  echo "--- Secret Manager"
  gc services enable secretmanager.googleapis.com && echo "enabled"
  exit 0
fi

if [ "$MODE" = backup ]; then
  [ "$TYPE" = CLOUD_SQL_INSTANCE ] || { echo "STOP: $DB is still a replica."; exit 1; }
  gc sql instances patch "$DB" --backup-start-time=20:00 --enable-point-in-time-recovery --quiet
  gc sql instances describe "$DB" \
    --format='value(settings.backupConfiguration.enabled,settings.backupConfiguration.pointInTimeRecoveryEnabled)'
  exit 0
fi

[ "$MODE" = run ] || { echo "Use: db-cutover.sh check|run|backup"; exit 1; }
[ "$TYPE" = CLOUD_SQL_INSTANCE ] || { echo "STOP: $DB is still a replica. Promote the migration job first."; exit 1; }
[ "$APP" = TERMINATED ] || { echo "STOP: stop vm-app first, so that no orders are written."; exit 1; }

PGPW=$(openssl rand -hex 24)
APPPW=$(openssl rand -hex 24)

echo "1/5 database login, rights and order numbering"
gc sql users set-password postgres --instance="$DB" --password="$PGPW" >/dev/null
# The SQL and both passwords reach vm-web over SSH on standard input.
{
  echo "export PGPASSWORD='$PGPW'"
  echo "psql 'host=$DBIP dbname=orders user=postgres sslmode=require' -X -q -At <<'SQL'"
  echo "\\set apppw '$APPPW'"
  cat "$HERE/db-cutover.sql"
  echo "SQL"
} | on_web "bash -e -s"

echo "2/5 password into Secret Manager, readable by vm-app only"
gc secrets describe "$SECRET" >/dev/null 2>&1 || gc secrets create "$SECRET" --replication-policy=automatic
printf '%s' "$APPPW" | gc secrets versions add "$SECRET" --data-file=-
gc secrets add-iam-policy-binding "$SECRET" --member="serviceAccount:$APP_SA" \
  --role=roles/secretmanager.secretAccessor >/dev/null
unset PGPW APPPW

echo "3/5 db.shopdemo.internal now points to Cloud SQL"
gc dns record-sets update db.shopdemo.internal. --zone=mig-internal --type=A --ttl=60 --rrdatas="$DBIP"

echo "4/5 starting vm-app with the switch script"
gc compute instances set-service-account vm-app --zone="$Z" --service-account="$APP_SA" --scopes=cloud-platform
gc compute instances add-metadata vm-app --zone="$Z" \
  --metadata-from-file=windows-startup-script-ps1="$HERE/app-switch-db.ps1"
results() { gc compute instances get-serial-port-output vm-app --zone="$Z" 2>/dev/null \
  | grep -E 'DBSWITCH: (OK|FAILED)' || true; }
BEFORE=$(results | wc -l)
START=$(date +%s)
gc compute instances start vm-app --zone="$Z"

echo "5/5 waiting for the result (usually a few minutes)"
RESULT=""
while [ $(( $(date +%s) - START )) -lt 900 ]; do
  RESULT=$(results | tail -n +$((BEFORE + 1)) | tail -n 1)
  [ -n "$RESULT" ] && break
  sleep 15
done
echo "${RESULT:-No result after 15 minutes}"
case "$RESULT" in
  *"DBSWITCH: OK"*)
    gc compute instances remove-metadata vm-app --zone="$Z" --keys=windows-startup-script-ps1
    gc secrets remove-iam-policy-binding "$SECRET" --member="serviceAccount:$APP_SA" \
      --role=roles/secretmanager.secretAccessor >/dev/null
    echo "DATABASE CUT-OVER COMPLETE" ;;
  *) echo "NOT COMPLETE. Send this output."; exit 1 ;;
esac
