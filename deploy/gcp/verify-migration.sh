#!/usr/bin/env bash
set -Eeuo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: sudo $0 <migration-directory>" >&2
  exit 2
fi

MIGRATION_DIR="$(readlink -f "$1")"
DEPLOY_DIR="${DEPLOY_DIR:-/opt/halaltrack}"
COMPOSE_FILE="${COMPOSE_FILE:-deploy/compose/docker-compose.prod.yml}"
ACTUAL_COUNTS="$(mktemp)"
ACTUAL_ACCOUNTS="$(mktemp)"

cleanup() {
  rm -f -- "$ACTUAL_COUNTS" "$ACTUAL_ACCOUNTS"
}
trap cleanup EXIT

for required_file in table-counts.tsv demo-accounts.tsv storage-public.tar.gz; do
  if [[ ! -f "$MIGRATION_DIR/$required_file" ]]; then
    echo "Migration package is missing $required_file" >&2
    exit 1
  fi
done

cd "$DEPLOY_DIR"

compose() {
  docker compose --env-file .env -f "$COMPOSE_FILE" "$@"
}

curl --fail --silent --show-error http://127.0.0.1:8080/up >/dev/null

while IFS=$'\t' read -r table_name expected_count; do
  if [[ ! "$table_name" =~ ^[a-z0-9_]+$ || ! "$expected_count" =~ ^[0-9]+$ ]]; then
    echo "Invalid table count record for $table_name" >&2
    exit 1
  fi

  actual_count="$(
    compose exec -T db sh -lc \
      "MYSQL_PWD=\"\$MYSQL_ROOT_PASSWORD\" mariadb --user=root --batch --skip-column-names \"\$MYSQL_DATABASE\" --execute='SELECT COUNT(*) FROM \`$table_name\`;'" \
      </dev/null
  )"
  printf '%s\t%s\n' "$table_name" "$actual_count" >>"$ACTUAL_COUNTS"
done <"$MIGRATION_DIR/table-counts.tsv"

diff -u "$MIGRATION_DIR/table-counts.tsv" "$ACTUAL_COUNTS"

compose exec -T db sh -lc \
  'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mariadb --user=root --batch --skip-column-names "$MYSQL_DATABASE" --execute="SELECT email, role, registration_status FROM users WHERE email IN (\"admin@halalchain.my\", \"ali@processor.com\", \"driver@logistics.com\", \"manager@retailer.com\") ORDER BY FIELD(email, \"admin@halalchain.my\", \"ali@processor.com\", \"driver@logistics.com\", \"manager@retailer.com\");"' \
  >"$ACTUAL_ACCOUNTS"

diff -u "$MIGRATION_DIR/demo-accounts.tsv" "$ACTUAL_ACCOUNTS"

archive_file_count="$(tar -tzf "$MIGRATION_DIR/storage-public.tar.gz" | awk '!/\/$/ { count++ } END { print count + 0 }')"
restored_file_count="$(compose exec -T app sh -lc 'find /var/www/storage/app/public -type f | wc -l' | tr -d '[:space:]')"
if [[ "$archive_file_count" != "$restored_file_count" ]]; then
  echo "Storage file count mismatch: archive=$archive_file_count restored=$restored_file_count" >&2
  exit 1
fi

for container in halaltrack_mariadb_prod halaltrack_app_prod halaltrack_nginx_prod halaltrack_caddy_prod; do
  health="$(docker inspect --format '{{.State.Health.Status}}' "$container")"
  if [[ "$health" != healthy ]]; then
    echo "$container is not healthy: $health" >&2
    exit 1
  fi
done

cat "$ACTUAL_COUNTS"
cat "$ACTUAL_ACCOUNTS"
printf 'storage_files\t%s\n' "$restored_file_count"
echo "Migration verification passed."
