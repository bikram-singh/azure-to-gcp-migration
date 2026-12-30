#!/bin/sh
# Runs when the container starts: writes the page for Cloud Run.
set -e
TEMPLATE=/opt/shop/index.template.html OUT=/var/www/html/index.html /opt/shop/detect-cloud.sh
