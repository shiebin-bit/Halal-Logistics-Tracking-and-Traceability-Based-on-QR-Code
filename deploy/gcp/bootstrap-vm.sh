#!/usr/bin/env bash
set -Eeuo pipefail

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  echo "Run this script with sudo." >&2
  exit 1
fi

DEPLOY_DIR="/opt/halaltrack"
DEPLOY_USER=""
GCS_BACKUP_BUCKET=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --deploy-dir)
      DEPLOY_DIR="$2"
      shift 2
      ;;
    --deploy-user)
      DEPLOY_USER="$2"
      shift 2
      ;;
    --backup-bucket)
      GCS_BACKUP_BUCKET="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$DEPLOY_USER" || -z "$GCS_BACKUP_BUCKET" ]]; then
  echo "Usage: sudo $0 --deploy-user <linux-user> --backup-bucket <bucket-name> [--deploy-dir /opt/halaltrack]" >&2
  exit 2
fi

if ! id "$DEPLOY_USER" >/dev/null 2>&1; then
  echo "Linux deploy user does not exist: $DEPLOY_USER" >&2
  exit 1
fi

if [[ ! -f "$DEPLOY_DIR/deploy/gcp/backup.sh" ]]; then
  echo "Repository deployment files are missing from $DEPLOY_DIR" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl docker.io docker-compose-v2 gnupg gzip jq tar
systemctl enable --now docker
usermod -aG docker "$DEPLOY_USER"

if ! command -v gcloud >/dev/null 2>&1; then
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg \
    | gpg --dearmor --yes -o /etc/apt/keyrings/cloud.google.gpg
  echo "deb [signed-by=/etc/apt/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" \
    >/etc/apt/sources.list.d/google-cloud-sdk.list
  apt-get update
  apt-get install -y google-cloud-cli
fi

if ! swapon --show=NAME --noheadings | grep -qx /swapfile; then
  if [[ ! -f /swapfile ]]; then
    fallocate -l 2G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
  fi
  swapon /swapfile
fi

if ! grep -q '^/swapfile ' /etc/fstab; then
  echo '/swapfile none swap sw 0 0' >>/etc/fstab
fi

cat >/etc/sysctl.d/99-halaltrack.conf <<'EOF'
vm.swappiness=10
EOF
sysctl --system >/dev/null

install -d -o "$DEPLOY_USER" -g "$DEPLOY_USER" -m 0750 "$DEPLOY_DIR"
install -d -m 0700 /etc/halaltrack
install -d -m 0700 /var/backups/halaltrack

cat >/etc/halaltrack/backup.env <<EOF
GCS_BACKUP_BUCKET=$GCS_BACKUP_BUCKET
LOCAL_BACKUP_ROOT=/var/backups/halaltrack
LOCAL_RETENTION_DAYS=3
EOF
chmod 600 /etc/halaltrack/backup.env

cat >/etc/systemd/system/halaltrack-backup.service <<EOF
[Unit]
Description=HalalTrack MariaDB and upload backup
Requires=docker.service
After=docker.service network-online.target

[Service]
Type=oneshot
Environment=DEPLOY_DIR=$DEPLOY_DIR
Environment=COMPOSE_FILE=deploy/compose/docker-compose.prod.yml
ExecStart=/usr/bin/bash $DEPLOY_DIR/deploy/gcp/backup.sh scheduled
EOF

cat >/etc/systemd/system/halaltrack-backup.timer <<'EOF'
[Unit]
Description=Run HalalTrack backup daily at 02:00 Asia/Kuala_Lumpur

[Timer]
# 18:00 UTC is 02:00 the following day in Malaysia (UTC+8).
OnCalendar=*-*-* 18:00:00 UTC
Persistent=true
RandomizedDelaySec=300

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now halaltrack-backup.timer

docker --version
docker compose version
gcloud --version | head -n 1
swapon --show
systemctl list-timers halaltrack-backup.timer --no-pager

echo "VM bootstrap completed. Reconnect your SSH session before using Docker as $DEPLOY_USER."
