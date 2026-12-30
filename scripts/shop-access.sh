#!/usr/bin/env bash
# Allows only one public address to open the shop through the Google load balancer.
# Used because the project has no Cloud Armor quota. Run on the web server, as root:
#   shop-access.sh <your public IPv4 address>
# Google appends "<visitor address>,<load balancer address>" to X-Forwarded-For, so the
# second value from the end cannot be faked. The health check path stays open.
set -euo pipefail

IP="${1:?Usage: shop-access.sh <public IPv4 address>}"
[[ "$IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || { echo "Not an IPv4 address: $IP"; exit 1; }
CONF_DIR="${CONF_DIR:-/etc/nginx}"
RE="${IP//./\\.}"

cat > "$CONF_DIR/conf.d/shop-access.conf" <<EOF
geo \$remote_addr \$from_google_lb {
    default 0;
    130.211.0.0/22 1;
    35.191.0.0/16 1;
}
map \$http_x_forwarded_for \$shop_owner {
    default 0;
    "~(^|,)\s*${RE}\s*,\s*[0-9a-fA-F.:]+\$" 1;
}
map "\$from_google_lb:\$shop_owner:\$uri" \$shop_blocked {
    default 0;
    "~^1:0:(?!/healthz\$)" 1;
}
EOF

# Files in this folder are already included inside the shop's server block.
cat > "$CONF_DIR/shop/access.conf" <<'EOF'
if ($shop_blocked) { return 403; }
EOF

if [ -z "${SKIP_RELOAD:-}" ]; then
  nginx -t
  systemctl reload nginx
  echo "Shop access limited to $IP"
fi
