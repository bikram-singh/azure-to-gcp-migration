#!/usr/bin/env bash
# Writes the web page for the cloud this server is running on.
# It runs at every boot, so a copied server shows the right badge with no manual change.
set -euo pipefail

template=${TEMPLATE:-/opt/shop/index.template.html}
out=${OUT:-/var/www/html/index.html}
vendor=$(cat "${VENDOR_FILE:-/sys/class/dmi/id/sys_vendor}" 2>/dev/null || echo unknown)

case "$vendor" in
  *Microsoft*) cloud="Azure" ;;
  *Google*)    cloud="Google Cloud" ;;
  *)           cloud="Unknown" ;;
esac
# Cloud Run sets K_SERVICE and has no hardware vendor to read.
[ -n "${K_SERVICE:-}" ] && cloud="Google Cloud"

host=${K_SERVICE:-$(hostname -s | tr -cd 'A-Za-z0-9-')}

sed -e "s/__CLOUD__/$cloud/g" -e "s/__HOST__/$host/g" "$template" > "$out.tmp"
mv "$out.tmp" "$out"
chmod 644 "$out"
echo "Page written for: $cloud ($host)"
