#!/usr/bin/env bash
# Builds the web tier as a container and runs it on Cloud Run. Run in Google Cloud Shell,
# from the repository folder, after GCP Terraform > gcp-landing-zone has added the mig-run subnet.
#   bash scripts/cloudrun-web.sh <your public IPv4 address>
# Safe to run again. Traffic is moved with terraform/gcp-lb/traffic.tf.
set -euo pipefail

IP="${1:?Usage: cloudrun-web.sh <your public IPv4 address>}"
[[ "$IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || { echo "Not an IPv4 address: $IP"; exit 1; }
P=azure-to-gcp-mig
REGION=asia-south1
BUCKET="${P}-pictures"
BUILD_BUCKET="${P}-build"
IMAGE="${REGION}-docker.pkg.dev/${P}/shop/web:$(date +%Y%m%d-%H%M)"
BUILD_SA="build-web@${P}.iam.gserviceaccount.com"
RUN_SA="run-web@${P}.iam.gserviceaccount.com"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
gc() { gcloud --project="$P" "$@"; }
retry() { local n; for n in 1 2 3 4 5 6; do "$@" >/dev/null 2>/tmp/run.err && return 0; sleep 10; done; cat /tmp/run.err; return 1; }

gc compute networks subnets describe mig-run --region="$REGION" >/dev/null 2>&1 \
  || { echo "STOP: subnet mig-run is missing. Apply GCP Terraform > gcp-landing-zone first."; exit 1; }

echo "1/5 APIs"
gc services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com

echo "2/5 identities, registry and build bucket"
for sa in build-web run-web; do
  gc iam service-accounts describe "${sa}@${P}.iam.gserviceaccount.com" >/dev/null 2>&1 \
    || gc iam service-accounts create "$sa" --display-name="Web container: $sa"
done
gc artifacts repositories describe shop --location="$REGION" >/dev/null 2>&1 \
  || gc artifacts repositories create shop --location="$REGION" --repository-format=docker
gc storage buckets describe "gs://${BUILD_BUCKET}" >/dev/null 2>&1 \
  || gc storage buckets create "gs://${BUILD_BUCKET}" --location="$REGION" --uniform-bucket-level-access --public-access-prevention
retry gc artifacts repositories add-iam-policy-binding shop --location="$REGION" \
  --member="serviceAccount:${BUILD_SA}" --role=roles/artifactregistry.writer
retry gc storage buckets add-iam-policy-binding "gs://${BUILD_BUCKET}" \
  --member="serviceAccount:${BUILD_SA}" --role=roles/storage.objectAdmin
retry gc projects add-iam-policy-binding "$P" \
  --member="serviceAccount:${BUILD_SA}" --role=roles/logging.logWriter --condition=None
retry gc storage buckets add-iam-policy-binding "gs://${BUCKET}" \
  --member="serviceAccount:${RUN_SA}" --role=roles/storage.objectViewer

echo "3/5 building the image with Cloud Build"
sleep 30 # new permissions need a moment
gc builds submit "$HERE/app/web" --tag="$IMAGE" \
  --service-account="projects/${P}/serviceAccounts/${BUILD_SA}" \
  --gcs-source-staging-dir="gs://${BUILD_BUCKET}/source" --gcs-log-dir="gs://${BUILD_BUCKET}/logs"

echo "4/5 deploying to Cloud Run"
gc run deploy shop-web --region="$REGION" --image="$IMAGE" --service-account="$RUN_SA" \
  --ingress=internal-and-cloud-load-balancing --no-invoker-iam-check \
  --network=mig-vpc --subnet=mig-run --vpc-egress=private-ranges-only \
  --execution-environment=gen2 --port=8080 --cpu=1 --memory=512Mi --min-instances=0 --max-instances=3 \
  --add-volume="name=pictures,type=cloud-storage,bucket=${BUCKET},readonly=true" \
  --add-volume-mount="volume=pictures,mount-path=/var/www/pictures" \
  --set-env-vars="OWNER_IP_RE=${IP//./[.]}"

echo "5/5 check"
gc run services describe shop-web --region="$REGION" \
  --format='value(status.conditions[0].status, spec.template.spec.containers[0].image)'
echo "CLOUD RUN IS READY"
