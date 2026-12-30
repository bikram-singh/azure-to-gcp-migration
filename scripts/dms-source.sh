#!/usr/bin/env bash
# Prepares the Azure database for Database Migration Service: the pglogical extension and a
# separate migration user with read access and replication. Run in Azure Cloud Shell.
# The database is private, so the SQL runs on vm-web inside the VNet. Safe to run again.
set -euo pipefail

RG=rg-shop-azure

read -rsp "Database ADMIN password (nothing is shown): " ADMINPW; echo
read -rsp "NEW password for the migration user dms_user (16+ letters and digits): " DMSPW; echo
read -rsp "Type the new password again: " DMSPW2; echo
[ -n "$ADMINPW" ] || { echo "No admin password given"; exit 1; }
[ "$DMSPW" = "$DMSPW2" ] || { echo "The two new passwords differ"; exit 1; }
[[ "$DMSPW" =~ ^[A-Za-z0-9]{16,}$ ]] || { echo "Use at least 16 letters and digits"; exit 1; }

cat > /tmp/dms-remote.sh <<'REMOTE'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
command -v psql >/dev/null || { apt-get update -qq >/dev/null; apt-get install -y -qq postgresql-client >/dev/null; }
run() {
  PGPASSWORD="$ADMINPW" psql "host=db.shopdemo.internal port=5432 dbname=$1 user=shopadmin sslmode=require" \
    -X -q -v ON_ERROR_STOP=1 -v pw="$DMSPW" "${@:2}"
}
for db in postgres orders; do
  run "$db" <<'SQL'
CREATE EXTENSION IF NOT EXISTS pglogical;
SELECT 'CREATE ROLE dms_user LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dms_user') \gexec
ALTER ROLE dms_user WITH LOGIN REPLICATION PASSWORD :'pw';
GRANT USAGE ON SCHEMA pglogical TO PUBLIC;
GRANT USAGE ON SCHEMA public, pglogical TO dms_user;
GRANT SELECT ON ALL TABLES IN SCHEMA public, pglogical TO dms_user;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public, pglogical TO dms_user;
SQL
  echo "$db: extension and rights ready"
done
echo "--- checks"
run orders -At <<'SQL'
SELECT 'wal_level=' || current_setting('wal_level');
SELECT 'wal_sender_timeout=' || current_setting('wal_sender_timeout');
SELECT 'dms_user replication=' || rolreplication FROM pg_roles WHERE rolname = 'dms_user';
SELECT 'dms_user can read orders=' || has_table_privilege('dms_user', 'public.orders', 'SELECT');
SELECT 'tables without primary key=' || count(*) FROM pg_class c
 WHERE c.relkind = 'r' AND c.relnamespace = 'public'::regnamespace
   AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = c.oid AND i.indisprimary);
SQL
REMOTE

cleanup() {
  az vm run-command delete -g "$RG" --vm-name vm-web --name dms-source --yes >/dev/null 2>&1 || true
  rm -f /tmp/dms-remote.sh
}
trap cleanup EXIT

echo "Running on vm-web (1 to 3 minutes)"
az vm run-command create -g "$RG" --vm-name vm-web --name dms-source --location centralindia \
  --script "$(cat /tmp/dms-remote.sh)" \
  --protected-parameters ADMINPW="$ADMINPW" DMSPW="$DMSPW" -o none
unset ADMINPW DMSPW DMSPW2
az vm run-command show -g "$RG" --vm-name vm-web --name dms-source --instance-view \
  --query "instanceView.[executionState, output, error]" -o tsv
