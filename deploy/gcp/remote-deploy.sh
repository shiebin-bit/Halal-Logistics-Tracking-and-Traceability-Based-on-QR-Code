#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: sudo IMAGE_REF=<image> GHCR_USERNAME=<user> $0 <base64-token-file>" >&2
  exit 2
fi

: "${IMAGE_REF:?IMAGE_REF is required}"
: "${GHCR_USERNAME:?GHCR_USERNAME is required}"

TOKEN_FILE="$1"
DEPLOY_DIR="${DEPLOY_DIR:-/opt/halaltrack}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/compose/docker-compose.prod.yml}"
ENV_FILE="$DEPLOY_DIR/.env"
PREVIOUS_IMAGE=""
DEPLOY_SUCCEEDED=false
STORAGE_PROBE=""

cleanup() {
  if [[ -n "$STORAGE_PROBE" ]]; then
    docker exec halaltrack_app_prod rm -f -- "/var/www/storage/app/public/$STORAGE_PROBE" \
      >/dev/null 2>&1 || true
  fi
  unset GHCR_TOKEN
  rm -f -- "$TOKEN_FILE"
  docker logout ghcr.io >/dev/null 2>&1 || true
}

rollback() {
  if [[ "$DEPLOY_SUCCEEDED" == true || -z "$PREVIOUS_IMAGE" ]]; then
    return
  fi

  echo "Deployment failed; restoring image $PREVIOUS_IMAGE" >&2
  export BACKEND_IMAGE="$PREVIOUS_IMAGE"
  compose run --rm public-sync || true
  compose up -d app nginx caddy || true
}

trap 'rollback; cleanup' EXIT

if [[ ! -f "$TOKEN_FILE" || ! -s "$TOKEN_FILE" ]]; then
  echo "The temporary GHCR token file is missing or empty." >&2
  exit 1
fi

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Production environment file is missing: $ENV_FILE" >&2
  exit 1
fi

GHCR_TOKEN="$(base64 --decode <"$TOKEN_FILE")"
if [[ -z "$GHCR_TOKEN" ]]; then
  echo "The decoded GHCR token is empty." >&2
  exit 1
fi

cd "$DEPLOY_DIR"

compose() {
  docker compose --env-file .env -f "$COMPOSE_FILE" "$@"
}

PREVIOUS_IMAGE="$(docker inspect --format '{{.Config.Image}}' halaltrack_app_prod 2>/dev/null || true)"
if compose exec -T db healthcheck.sh --connect --innodb_initialized >/dev/null 2>&1; then
  DEPLOY_DIR="$DEPLOY_DIR" COMPOSE_FILE="$COMPOSE_FILE" \
    bash "$DEPLOY_DIR/deploy/gcp/backup.sh" predeploy
fi

printf '%s' "$GHCR_TOKEN" | docker login ghcr.io --username "$GHCR_USERNAME" --password-stdin

export BACKEND_IMAGE="$IMAGE_REF"
compose pull app public-sync runtime-init
compose up -d db

for _ in $(seq 1 30); do
  if compose exec -T db healthcheck.sh --connect --innodb_initialized >/dev/null 2>&1; then
    break
  fi
  sleep 2
done
compose exec -T db healthcheck.sh --connect --innodb_initialized >/dev/null

compose run --rm public-sync
compose run --rm runtime-init
compose up -d app nginx caddy
compose exec -T app php artisan migrate --force

curl --fail --silent --show-error --retry 12 --retry-delay 5 http://127.0.0.1:8080/up >/dev/null
STORAGE_PROBE="halaltrack-storage-probe-${RANDOM}-${RANDOM}.txt"
printf 'halaltrack-storage-ok' \
  | docker exec -i halaltrack_app_prod sh -lc "cat >'/var/www/storage/app/public/$STORAGE_PROBE'"
[[ "$(curl --fail --silent --show-error "http://127.0.0.1:8080/storage/$STORAGE_PROBE")" == \
  "halaltrack-storage-ok" ]]
for _ in $(seq 1 12); do
  if [[ "$(docker inspect --format '{{.State.Health.Status}}' halaltrack_caddy_prod 2>/dev/null || true)" == healthy ]]; then
    break
  fi
  sleep 5
done
[[ "$(docker inspect --format '{{.State.Health.Status}}' halaltrack_caddy_prod)" == healthy ]]

printf '%s\n' "$IMAGE_REF" >"$DEPLOY_DIR/.last-successful-image"
docker image prune -f >/dev/null
DEPLOY_SUCCEEDED=true

echo "Deployment completed: $IMAGE_REF"
