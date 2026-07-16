#!/usr/bin/env bash
set -Eeuo pipefail

DEPLOY_DIR="${DEPLOY_DIR:-/opt/halaltrack}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/compose/docker-compose.prod.yml}"
BACKUP_ENV_FILE="${BACKUP_ENV_FILE:-/etc/halaltrack/backup.env}"
BACKUP_KIND="${1:-scheduled}"

if [[ ! -f "$BACKUP_ENV_FILE" ]]; then
  echo "Backup configuration is missing: $BACKUP_ENV_FILE" >&2
  exit 1
fi

# This file is root-managed and contains only backup configuration.
# shellcheck disable=SC1090
source "$BACKUP_ENV_FILE"

: "${GCS_BACKUP_BUCKET:?GCS_BACKUP_BUCKET must be set in $BACKUP_ENV_FILE}"

if [[ "$GCS_BACKUP_BUCKET" == gs://* ]]; then
  BUCKET_URI="${GCS_BACKUP_BUCKET%/}"
else
  BUCKET_URI="gs://${GCS_BACKUP_BUCKET%/}"
fi

LOCAL_BACKUP_ROOT="${LOCAL_BACKUP_ROOT:-/var/backups/halaltrack}"
LOCAL_RETENTION_DAYS="${LOCAL_RETENTION_DAYS:-3}"
TIMESTAMP="$(date -u +'%Y%m%dT%H%M%SZ')"
BACKUP_DIR="${LOCAL_BACKUP_ROOT}/${BACKUP_KIND}-${TIMESTAMP}"

cd "$DEPLOY_DIR"
mkdir -p "$BACKUP_DIR"

compose() {
  docker compose --env-file .env -f "$COMPOSE_FILE" "$@"
}

if ! compose exec -T db healthcheck.sh --connect --innodb_initialized >/dev/null 2>&1; then
  echo "MariaDB is not healthy; refusing to create an incomplete backup." >&2
  exit 1
fi

compose exec -T db sh -lc \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mariadb-dump --user=root --single-transaction --quick --routines --triggers --events --default-character-set=utf8mb4 "$MYSQL_DATABASE"' \
  | gzip -9 >"$BACKUP_DIR/database.sql.gz"

if compose ps --status running --services | grep -qx app; then
  compose exec -T app tar -czf - -C /var/www/storage/app/public . \
    >"$BACKUP_DIR/storage-public.tar.gz"
else
  compose run --rm --no-deps -T app tar -czf - -C /var/www/storage/app/public . \
    >"$BACKUP_DIR/storage-public.tar.gz"
fi

compose exec -T db sh -lc \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD"; export MYSQL_PWD; : > /tmp/halaltrack-table-counts.tsv; mariadb --user=root --batch --skip-column-names "$MYSQL_DATABASE" -e "SELECT table_name FROM information_schema.tables WHERE table_schema = DATABASE() ORDER BY table_name;" | while IFS= read -r table_name; do case "$table_name" in (*[!a-zA-Z0-9_]*) exit 1;; esac; table_count="$(mariadb --user=root --batch --skip-column-names "$MYSQL_DATABASE" -e "SELECT COUNT(*) FROM $table_name;")"; printf "%s\t%s\n" "$table_name" "$table_count" >> /tmp/halaltrack-table-counts.tsv; done; cat /tmp/halaltrack-table-counts.tsv; rm -f /tmp/halaltrack-table-counts.tsv' \
  >"$BACKUP_DIR/table-counts.tsv"

(
  cd "$BACKUP_DIR"
  sha256sum database.sql.gz storage-public.tar.gz table-counts.tsv >SHA256SUMS
)

cat >"$BACKUP_DIR/metadata.txt" <<EOF
kind=$BACKUP_KIND
created_utc=$TIMESTAMP
hostname=$(hostname)
image=$(docker inspect --format '{{.Config.Image}}' halaltrack_app_prod 2>/dev/null || true)
EOF

gcloud storage cp --recursive "$BACKUP_DIR" "$BUCKET_URI/$BACKUP_KIND/"
find "$LOCAL_BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d -mtime "+$LOCAL_RETENTION_DAYS" -exec rm -rf -- {} +

echo "Backup uploaded to $BUCKET_URI/$BACKUP_KIND/$(basename "$BACKUP_DIR")"
