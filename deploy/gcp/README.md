# Google Compute Engine Deployment

This deployment removes the local Cloudflare Tunnel from the HalalTrack runtime. Cloudflare remains DNS-only, while all application traffic terminates on a Google Compute Engine VM.

```text
Flutter / browser
        |
Cloudflare DNS-only
        |
GCE static IPv4 :80/:443
        |
      Caddy
        |
      Nginx
        |
Laravel PHP-FPM
        |
MariaDB + persistent Docker volumes
```

## Fixed deployment shape

- Region and zone: `asia-southeast1`, `asia-southeast1-b`
- VM: `halaltrack-demo`, Ubuntu 24.04, `e2-small`
- Boot disk: 30 GB `pd-balanced`
- Swap: 2 GB
- Public ports: TCP 80/443 and UDP 443
- Administrative access: IAP TCP forwarding to port 22 only
- Database: internal Docker network only; port 3306 is never published
- Install directory: `/opt/halaltrack`
- Production URL: `https://halaltrack.shiebindev.com`
- Staging URL: `https://gcp-halaltrack.shiebindev.com`
- Backups: regional Cloud Storage bucket with a 14-day lifecycle

## 1. Provision Google Cloud resources

Billing must already be linked to the selected Google Cloud project. Run the provision script from Cloud Shell or any authenticated Linux shell with the Google Cloud CLI:

```bash
export GCP_PROJECT_ID="your-project-id"
export GITHUB_REPOSITORY="shiebin-bit/Halal-Logistics-Tracking-and-Traceability-Based-on-QR-Code"
export GITHUB_REPOSITORY_ID="1132052241"
bash deploy/gcp/provision-gcp.sh
```

The script creates a dedicated VPC and subnet, web and IAP firewall rules, a static IP, service accounts, a backup bucket, the VM, and a repository-ID/branch-scoped Workload Identity Federation provider. The numeric repository ID prevents a renamed or recreated repository from inheriting deployment trust. The script is idempotent and prints the GitHub variable values at the end.

Do not create a service-account JSON key. GitHub Actions authenticates with OIDC and Workload Identity Federation.

## 2. Put the deployment assets on the VM

Copy the repository to the VM through IAP. The following commands run from the repository root:

```bash
gcloud compute ssh halaltrack-demo \
  --project "$GCP_PROJECT_ID" \
  --zone asia-southeast1-b \
  --tunnel-through-iap \
  --command 'sudo mkdir -p /opt/halaltrack && sudo chown "$USER":"$USER" /opt/halaltrack'

tar -czf /tmp/halaltrack-bootstrap.tar.gz deploy backend/halal_traceability_api/docker/nginx/default.conf

gcloud compute scp /tmp/halaltrack-bootstrap.tar.gz \
  halaltrack-demo:/tmp/ \
  --project "$GCP_PROJECT_ID" \
  --zone asia-southeast1-b \
  --tunnel-through-iap

gcloud compute ssh halaltrack-demo \
  --project "$GCP_PROJECT_ID" \
  --zone asia-southeast1-b \
  --tunnel-through-iap \
  --command 'sudo tar -xzf /tmp/halaltrack-bootstrap.tar.gz -C /opt/halaltrack'
```

Determine the OS Login username with `whoami` in the VM, then bootstrap it:

```bash
sudo bash /opt/halaltrack/deploy/gcp/bootstrap-vm.sh \
  --deploy-user "$(whoami)" \
  --backup-bucket "YOUR_PROJECT_ID-halaltrack-backups"
```

Reconnect after the script completes so Docker group membership takes effect.

## 3. Create the production environment file

For a migration from the existing local Laravel environment, use the helper
to preserve the current APP_KEY, SMTP credentials, and Gemini key while
generating new database passwords directly on the VM:

```bash
python3 /opt/halaltrack/deploy/gcp/prepare-production-env.py \
  --source /tmp/halaltrack-source.env \
  --output /opt/halaltrack/.env \
  --tls-email you@example.com
rm -f /tmp/halaltrack-source.env
```

The helper writes the production file with mode `600` and never prints secret
values. For a manual setup instead:

```bash
sudo cp /opt/halaltrack/deploy/gcp/.env.gcp.example /opt/halaltrack/.env
sudo chmod 600 /opt/halaltrack/.env
sudo editor /opt/halaltrack/.env
```

Preserve the existing Laravel `APP_KEY`. Generate new long random MariaDB root and application passwords. Copy the current Brevo and Gemini values without printing them to a terminal transcript.

The following values belong only in `/opt/halaltrack/.env`, never in GitHub:

- `APP_KEY`
- `MYSQL_ROOT_PASSWORD`
- `DB_PASSWORD`
- `MAIL_PASSWORD`
- `GEMINI_API_KEY`

## 4. Configure GitHub Actions

Open `Settings > Secrets and variables > Actions`, or use the supplied PowerShell helper after `provision-gcp.sh` prints the resource identifiers:

```powershell
.\deploy\gcp\configure-github.ps1 `
  -ProjectId "your-project-id" `
  -WorkloadIdentityProvider "projects/123456789/locations/global/workloadIdentityPools/github/providers/halaltrack" `
  -DeployServiceAccount "halaltrack-deployer@your-project-id.iam.gserviceaccount.com"
```

Repository variables:

| Name | Value |
| --- | --- |
| `GCP_PROJECT_ID` | Google Cloud project ID |
| `GCP_WORKLOAD_IDENTITY_PROVIDER` | Full provider resource printed by `provision-gcp.sh` |
| `GCP_DEPLOY_SERVICE_ACCOUNT` | `halaltrack-deployer@PROJECT_ID.iam.gserviceaccount.com` |
| `GCE_INSTANCE_NAME` | `halaltrack-demo` |
| `GCE_ZONE` | `asia-southeast1-b` |
| `GCE_DEPLOY_DIR` | `/opt/halaltrack` |
| `GHCR_USERNAME` | `shiebin-bit` |
| `GHCR_IMAGE` | `ghcr.io/shiebin-bit/halal-track-backend` |
| `PRODUCTION_URL` | `https://halaltrack.shiebindev.com` |

Repository secret:

| Name | Required permission |
| --- | --- |
| `GHCR_TOKEN` | Personal access token (classic), `read:packages` only |

The old `VPS_HOST`, `VPS_PORT`, `VPS_USER`, and `VPS_SSH_KEY` secrets are no longer used and can be deleted after the GCE deployment succeeds.

## 5. Export and import the demo data

Start Docker Desktop and the current local stack. From PowerShell:

```powershell
.\deploy\gcp\export-local-data.ps1
```

The command creates an ignored package under `tmp/gcp-migration/` containing:

- `database.sql.gz`
- `storage-public.tar.gz`
- table counts
- the four required demo account rows
- SHA-256 checksums

The export fails if any demo account is missing. Do not change DNS when export validation fails.

Upload that timestamp directory through IAP, then restore on the VM:

```bash
sudo bash /opt/halaltrack/deploy/gcp/restore.sh /path/to/TIMESTAMP --confirm
```

For a Cloud Storage backup, pass its full object prefix instead:

```bash
sudo bash /opt/halaltrack/deploy/gcp/restore.sh \
  gs://YOUR_BUCKET/scheduled/scheduled-TIMESTAMP \
  --confirm
```

## 6. First deployment and automatic CD

After `.env` and the migrated data are present, trigger `Backend CD - Google Compute Engine` manually with `verify_external_url` disabled. This proves the VM-local `/up` health check before DNS changes.

Subsequent successful Backend CI runs on `main` deploy the exact `sha-*` GHCR image automatically. Each deployment:

1. uploads only deployment assets through IAP;
2. creates a pre-deploy database and upload backup;
3. pulls the exact image;
4. synchronizes Laravel public assets;
5. starts MariaDB, PHP-FPM, Nginx, and Caddy;
6. runs migrations;
7. checks both the VM-local and public `/up` endpoints;
8. restores the previous image if deployment fails.

## 7. DNS cutover

1. Create a DNS-only `A` record for `gcp-halaltrack.shiebindev.com` pointing to the GCE static IP.
2. Confirm valid HTTPS and run all role-based smoke tests on the staging hostname.
3. Reduce the existing `halaltrack.shiebindev.com` TTL to 300 seconds.
4. Replace its Tunnel/CNAME record with a DNS-only `A` record pointing to the same GCE static IP.
5. Keep the old Tunnel configuration for 24 hours without normal traffic.
6. When the production URL remains healthy for 24 hours, delete the Tunnel route.

The existing Flutter APK does not need rebuilding when it already uses `https://halaltrack.shiebindev.com` as `API_ORIGIN`.

## 8. Monitoring, backup, and recovery checks

Create a public Cloud Monitoring uptime check for:

```text
https://halaltrack.shiebindev.com/up
```

Attach an email notification channel. Test the alert before presentation day.

Verify the scheduled timer and run one backup manually:

```bash
sudo systemctl list-timers halaltrack-backup.timer
sudo systemctl start halaltrack-backup.service
sudo journalctl -u halaltrack-backup.service --no-pager
gcloud storage ls "gs://YOUR_BUCKET/scheduled/"
```

Perform one restore rehearsal before presentation. A backup that has never been restored is not considered verified.
