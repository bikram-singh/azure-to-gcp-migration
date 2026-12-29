#!/usr/bin/env bash
# Lets Nginx read the product pictures from the object store of the cloud it is running on,
# using the server's own identity. No key or password is stored. A timer runs this to renew the token.
set -euo pipefail

# shellcheck disable=SC1090
. "${ENV_FILE:-/etc/shop/pictures.env}" # AZURE_ACCOUNT and GCP_BUCKET
out=${OUT:-/etc/nginx/shop/pictures.conf}
vendor=$(cat "${VENDOR_FILE:-/sys/class/dmi/id/sys_vendor}" 2>/dev/null || echo unknown)
read_token='import json,sys; print(json.load(sys.stdin)["access_token"])'
extra=""

case "$vendor" in
  *Microsoft*)
    token=$(curl -fsS -H 'Metadata: true' \
      'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fstorage.azure.com%2F' |
      python3 -c "$read_token")
    host="${AZURE_ACCOUNT}.blob.core.windows.net"
    path="/pictures/"
    store="Azure Blob Storage"
    extra="proxy_set_header x-ms-version 2023-11-03;"
    ;;
  *Google*)
    token=$(curl -fsS -H 'Metadata-Flavor: Google' \
      'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token' |
      python3 -c "$read_token")
    host="storage.googleapis.com"
    path="/${GCP_BUCKET}/"
    store="Cloud Storage"
    ;;
  *)
    echo "Unknown cloud, no picture store set"
    exit 0
    ;;
esac

# The file holds a short-lived token, so only root can read it.
umask 077
cat > "$out.tmp" <<CONF
location ~ ^/images/([a-z0-9-]+\\.png)\$ {
    limit_except GET { deny all; }
    proxy_pass https://${host}${path}\$1;
    proxy_ssl_server_name on;
    proxy_set_header Host ${host};
    proxy_set_header Authorization "Bearer ${token}";
    ${extra}
    add_header X-Picture-Store "${store}" always;
    add_header X-Content-Type-Options nosniff always;
}
CONF
mv "$out.tmp" "$out"
if [ -z "${NO_RELOAD:-}" ] && systemctl is-active --quiet nginx; then
  nginx -t -q && systemctl reload nginx
fi
echo "Pictures read from: $store"
