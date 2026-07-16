#!/usr/bin/env bash
set -Eeuo pipefail

: "${GCP_PROJECT_ID:?Set GCP_PROJECT_ID}"

GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-shiebin-bit/Halal-Logistics-Tracking-and-Traceability-Based-on-QR-Code}"
GITHUB_REPOSITORY_ID="${GITHUB_REPOSITORY_ID:-1132052241}"
REGION="${GCP_REGION:-asia-southeast1}"
ZONE="${GCE_ZONE:-asia-southeast1-b}"
INSTANCE_NAME="${GCE_INSTANCE_NAME:-halaltrack-demo}"
MACHINE_TYPE="${GCE_MACHINE_TYPE:-e2-small}"
ADDRESS_NAME="${GCE_ADDRESS_NAME:-halaltrack-ip}"
NETWORK_NAME="${GCE_NETWORK_NAME:-halaltrack-vpc}"
SUBNET_NAME="${GCE_SUBNET_NAME:-halaltrack-subnet}"
BACKUP_BUCKET="${GCS_BACKUP_BUCKET:-${GCP_PROJECT_ID}-halaltrack-backups}"
WIF_POOL="${GCP_WIF_POOL:-github}"
WIF_PROVIDER="${GCP_WIF_PROVIDER:-halaltrack}"
VM_SERVICE_ACCOUNT_NAME="halaltrack-vm"
DEPLOY_SERVICE_ACCOUNT_NAME="halaltrack-deployer"

gcloud config set project "$GCP_PROJECT_ID" >/dev/null

ACTIVE_ACCOUNT="$(gcloud auth list --filter=status:ACTIVE --format='value(account)' | head -n 1)"
if [[ -z "$ACTIVE_ACCOUNT" ]]; then
  echo "No active gcloud account. Run gcloud auth login first." >&2
  exit 1
fi

gcloud services enable \
  compute.googleapis.com \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  iap.googleapis.com \
  monitoring.googleapis.com \
  sts.googleapis.com \
  storage.googleapis.com

if ! gcloud compute networks describe "$NETWORK_NAME" >/dev/null 2>&1; then
  gcloud compute networks create "$NETWORK_NAME" --subnet-mode=custom
fi

if ! gcloud compute networks subnets describe "$SUBNET_NAME" --region "$REGION" >/dev/null 2>&1; then
  gcloud compute networks subnets create "$SUBNET_NAME" \
    --network "$NETWORK_NAME" \
    --region "$REGION" \
    --range 10.20.0.0/24
fi

if ! gcloud compute firewall-rules describe halaltrack-allow-web >/dev/null 2>&1; then
  gcloud compute firewall-rules create halaltrack-allow-web \
    --network "$NETWORK_NAME" \
    --direction INGRESS \
    --action ALLOW \
    --rules tcp:80,tcp:443,udp:443 \
    --source-ranges 0.0.0.0/0 \
    --target-tags halaltrack-web
fi

if ! gcloud compute firewall-rules describe halaltrack-allow-iap-ssh >/dev/null 2>&1; then
  gcloud compute firewall-rules create halaltrack-allow-iap-ssh \
    --network "$NETWORK_NAME" \
    --direction INGRESS \
    --action ALLOW \
    --rules tcp:22 \
    --source-ranges 35.235.240.0/20 \
    --target-tags halaltrack-iap
fi

if ! gcloud compute addresses describe "$ADDRESS_NAME" --region "$REGION" >/dev/null 2>&1; then
  gcloud compute addresses create "$ADDRESS_NAME" --region "$REGION" --network-tier PREMIUM
fi
STATIC_IP="$(gcloud compute addresses describe "$ADDRESS_NAME" --region "$REGION" --format='value(address)')"

VM_SERVICE_ACCOUNT="${VM_SERVICE_ACCOUNT_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
DEPLOY_SERVICE_ACCOUNT="${DEPLOY_SERVICE_ACCOUNT_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"

if ! gcloud iam service-accounts describe "$VM_SERVICE_ACCOUNT" >/dev/null 2>&1; then
  gcloud iam service-accounts create "$VM_SERVICE_ACCOUNT_NAME" --display-name "HalalTrack VM runtime"
fi
if ! gcloud iam service-accounts describe "$DEPLOY_SERVICE_ACCOUNT" >/dev/null 2>&1; then
  gcloud iam service-accounts create "$DEPLOY_SERVICE_ACCOUNT_NAME" --display-name "HalalTrack GitHub deployer"
fi

if ! gcloud storage buckets describe "gs://$BACKUP_BUCKET" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://$BACKUP_BUCKET" \
    --location "$REGION" \
    --uniform-bucket-level-access
  gcloud storage buckets update "gs://$BACKUP_BUCKET" --public-access-prevention
fi
gcloud storage buckets update "gs://$BACKUP_BUCKET" \
  --lifecycle-file "$(dirname "$0")/storage-lifecycle.json"
gcloud storage buckets add-iam-policy-binding "gs://$BACKUP_BUCKET" \
  --member "serviceAccount:$VM_SERVICE_ACCOUNT" \
  --role roles/storage.objectUser >/dev/null

if ! gcloud compute instances describe "$INSTANCE_NAME" --zone "$ZONE" >/dev/null 2>&1; then
  gcloud compute instances create "$INSTANCE_NAME" \
    --zone "$ZONE" \
    --machine-type "$MACHINE_TYPE" \
    --network "$NETWORK_NAME" \
    --subnet "$SUBNET_NAME" \
    --address "$STATIC_IP" \
    --network-tier PREMIUM \
    --tags halaltrack-web,halaltrack-iap \
    --image-family ubuntu-2404-lts-amd64 \
    --image-project ubuntu-os-cloud \
    --boot-disk-size 30GB \
    --boot-disk-type pd-balanced \
    --service-account "$VM_SERVICE_ACCOUNT" \
    --scopes cloud-platform \
    --metadata enable-oslogin=TRUE
fi

for role in roles/compute.viewer roles/compute.osAdminLogin roles/iap.tunnelResourceAccessor; do
  gcloud projects add-iam-policy-binding "$GCP_PROJECT_ID" \
    --member "serviceAccount:$DEPLOY_SERVICE_ACCOUNT" \
    --role "$role" \
    --condition=None >/dev/null
done
gcloud iam service-accounts add-iam-policy-binding "$VM_SERVICE_ACCOUNT" \
  --member "serviceAccount:$DEPLOY_SERVICE_ACCOUNT" \
  --role roles/iam.serviceAccountUser >/dev/null

if ! gcloud iam workload-identity-pools describe "$WIF_POOL" --location global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools create "$WIF_POOL" \
    --location global \
    --display-name "GitHub Actions"
fi

if ! gcloud iam workload-identity-pools providers describe "$WIF_PROVIDER" \
  --workload-identity-pool "$WIF_POOL" --location global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools providers create-oidc "$WIF_PROVIDER" \
    --workload-identity-pool "$WIF_POOL" \
    --location global \
    --display-name "HalalTrack GitHub provider" \
    --issuer-uri https://token.actions.githubusercontent.com \
    --attribute-mapping "google.subject=assertion.sub,attribute.actor=assertion.actor,attribute.repository=assertion.repository,attribute.repository_id=assertion.repository_id,attribute.ref=assertion.ref" \
    --attribute-condition "assertion.repository_id=='$GITHUB_REPOSITORY_ID' && assertion.ref=='refs/heads/main'"
fi

PROJECT_NUMBER="$(gcloud projects describe "$GCP_PROJECT_ID" --format='value(projectNumber)')"
WIF_PROVIDER_RESOURCE="projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${WIF_POOL}/providers/${WIF_PROVIDER}"
WIF_MEMBER="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${WIF_POOL}/attribute.repository_id/${GITHUB_REPOSITORY_ID}"

gcloud iam service-accounts add-iam-policy-binding "$DEPLOY_SERVICE_ACCOUNT" \
  --member "$WIF_MEMBER" \
  --role roles/iam.workloadIdentityUser >/dev/null

cat <<EOF

Google Cloud resources are ready.

Static IP: $STATIC_IP
Backup bucket: $BACKUP_BUCKET

GitHub repository variables:
GCP_PROJECT_ID=$GCP_PROJECT_ID
GCP_WORKLOAD_IDENTITY_PROVIDER=$WIF_PROVIDER_RESOURCE
GCP_DEPLOY_SERVICE_ACCOUNT=$DEPLOY_SERVICE_ACCOUNT
GCE_INSTANCE_NAME=$INSTANCE_NAME
GCE_ZONE=$ZONE
GCE_DEPLOY_DIR=/opt/halaltrack
GHCR_USERNAME=shiebin-bit
GHCR_IMAGE=ghcr.io/shiebin-bit/halal-track-backend
PRODUCTION_URL=https://halaltrack.shiebindev.com

Next: copy the repository to the VM, create /opt/halaltrack/.env, and run bootstrap-vm.sh.
EOF
