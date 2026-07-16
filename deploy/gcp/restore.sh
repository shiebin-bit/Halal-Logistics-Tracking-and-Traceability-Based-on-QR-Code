#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 2 || "$2" != "--confirm" ]]; then
  echo "Usage: sudo $0 <local-backup-directory|gs://bucket/path> --confirm" >&2
  exit 2
fi

SOURCE="$1"
DEPLOY_DIR="${DEPLOY_DIR:-/opt/halaltrack}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/compose/docker-compose.prod.yml}"
WORK_DIR=""

cleanup() {
  if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    rm -rf -- "$WORK_DIR"
  fi
}
trap cleanup EXIT

if [[ "$SOURCE" == gs://* ]]; then
  WORK_DIR="$(mktemp -d)"
  gcloud storage cp --recursive "$SOURCE" "$WORK_DIR/"
  if [[ -f "$WORK_DIR/database.sql.gz" ]]; then
    BACKUP_DIR="$WORK_DIR"
  else
    BACKUP_DIR="$(find "$WORK_DIR" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
  fi
else
  BACKUP_DIR="$(readlink -f "$SOURCE")"
fi

for required_file in database.sql.gz storage-public.tar.gz table-counts.tsv SHA256SUMS; do
  if [[ ! -f "$BACKUP_DIR/$required_file" ]]; then
    echo "Backup is missing $required_file: $BACKUP_DIR" >&2
    exit 1
  fi
done

(
  cd "$BACKUP_DIR"
  sha256sum --check SHA256SUMS
)

cd "$DEPLOY_DIR"

compose() {
  docker compose --env-file .env -f "$COMPOSE_FILE" "$@"
}

compose up -d db
for _ in $(seq 1 30); do
  if compose exec -T db healthcheck.sh --connect --innodb_initialized >/dev/null 2>&1; then
    break
  fi
  sleep 2
done
compose exec -T db healthcheck.sh --connect --innodb_initialized >/dev/null

compose stop caddy nginx app >/dev/null 2>&1 || true

gzip -dc "$BACKUP_DIR/database.sql.gz" \
  | compose exec -T db sh -lc \
      'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mariadb --user=root --default-character-set=utf8mb4 "$MYSQL_DATABASE"'

compose run --rm --no-deps -T app sh -lc \
  'find /var/www/storage/app/public -mindepth 1 -maxdepth 1 -exec rm -rf {} +; tar -xzf - -C /var/www/storage/app/public' \
  <"$BACKUP_DIR/storage-public.tar.gz"

compose run --rm public-sync
compose run --rm runtime-init
compose up -d app nginx caddy
compose exec -T app php artisan migrate --force

curl --fail --silent --show-error --retry 12 --retry-delay 5 http://127.0.0.1:8080/up >/dev/null
for _ in $(seq 1 12); do
  if [[ "$(docker inspect --format '{{.State.Health.Status}}' halaltrack_caddy_prod 2>/dev/null || true)" == healthy ]]; then
    break
  fi
  sleep 5
done
[[ "$(docker inspect --format '{{.State.Health.Status}}' halaltrack_caddy_prod)" == healthy ]]
echo "Restore completed and local health check passed."
