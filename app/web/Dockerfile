# The web tier as a container for Cloud Run: the same page and the same /api proxy as vm-web.
# The pictures bucket is mounted read-only at /var/www/pictures by Cloud Run.
FROM mirror.gcr.io/library/nginx:stable
ENV PORT=8080 NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1 OWNER_IP_RE=nobody
COPY cloudrun.conf.template /etc/nginx/templates/default.conf.template
COPY index.template.html /opt/shop/index.template.html
COPY detect-cloud.sh /opt/shop/detect-cloud.sh
COPY cloudrun-page.sh /docker-entrypoint.d/40-shop-page.sh
RUN chmod 755 /opt/shop/detect-cloud.sh /docker-entrypoint.d/40-shop-page.sh && mkdir -p /var/www/html /var/www/pictures
