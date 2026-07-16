# Deployment Assets

HalalTrack production deployment now targets Google Compute Engine. The application runs continuously on a GCE VM; Cloudflare is retained only as the DNS provider and no Cloudflare Tunnel is required.

## Layout

- `compose/docker-compose.prod.yml`: hardened production stack for Caddy, Nginx, Laravel PHP-FPM, and MariaDB
- `gcp/provision-gcp.sh`: creates the GCP network, firewall rules, static IP, VM, service accounts, backup bucket, and Workload Identity Federation provider
- `gcp/bootstrap-vm.sh`: installs the VM runtime, swap, backup configuration, and systemd timer
- `gcp/backup.sh` and `gcp/restore.sh`: Cloud Storage backup and verified restore paths
- `gcp/export-local-data.ps1`: exports the existing local demo database and uploaded files
- `gcp/configure-github.ps1`: configures non-secret repository variables and the GHCR pull secret
- `gcp/README.md`: complete provisioning, migration, DNS cutover, and GitHub configuration runbook

Local development continues to use the root-level `docker-compose.yml` and optional `docker-compose.dev.yml` override.

See [Google Compute Engine Deployment](gcp/README.md) for the full procedure.
