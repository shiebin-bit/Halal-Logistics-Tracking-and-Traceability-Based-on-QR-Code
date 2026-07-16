<p align="center">
  <img src="frontend/halal_traceability_app/assets/images/logo.png" alt="HalalTrack Logo" width="120">
</p>

<h1 align="center">HalalTrack</h1>

<p align="center">
  A multi-role halal logistics and traceability platform for batch verification, cold-chain events, approval workflows, and public consumer transparency.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Laravel-12-FF2D20?style=for-the-badge&logo=laravel&logoColor=white" alt="Laravel 12">
  <img src="https://img.shields.io/badge/Flutter-Mobile%20App-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter">
  <img src="https://img.shields.io/badge/Docker-Ready-2496ED?style=for-the-badge&logo=docker&logoColor=white" alt="Docker">
  <img src="https://img.shields.io/badge/GitHub%20Actions-CI%2FCD-2088FF?style=for-the-badge&logo=githubactions&logoColor=white" alt="GitHub Actions">
</p>

## Why This Project Exists

HalalTrack is built to make halal supply chain handling easier to verify, easier to audit, and easier to present. It combines a Laravel backend, a Flutter mobile app, public traceability access, and Docker-based infrastructure into one workflow-driven system.

Instead of treating traceability as a static record, the platform captures actual batch movement, role ownership, checkpoint submissions, incident reporting, and certificate governance across the supply chain.

## What It Covers

- Multi-role access for `admin`, `processor`, `logistics`, `retailer`, and `consumer`
- Backend-generated QR traceability for halal product batches
- Public consumer lookup with sanitized batch visibility
- Batch lifecycle management with certificate metadata and manifest export
- Logistics checkpoint verification with temperature, notes, and signatures
- Checkpoint-based route map rendering on real OpenStreetMap tiles for consumer, admin, and logistics views
- Lightweight admin reporting snapshot and certificate governance summary views
- Gemini-powered role assistant for `processor`, `logistics`, and `retailer` through a Laravel backend proxy
- Brevo-backed SMTP email delivery for production-style demo mail flows
- Retailer acceptance and rejection workflow
- Admin approval flow for partner onboarding and certificate control
- biometric login can be activated from the login screen after one successful sign-in
- Dockerized backend runtime for local development and production deployment
- GitHub Actions CI for backend tests, frontend checks, and Docker image build
- GHCR backend image publishing and Google Compute Engine deployment through GitHub OIDC, Workload Identity Federation, and IAP

## Role Snapshot

| Role | Main Responsibility |
| --- | --- |
| `admin` | approve users, review pending registrations, view platform stats, govern certificates |
| `processor` | create batches, attach halal certificate details, manage processor inventory |
| `logistics` | scan QR batches, submit checkpoints, report incidents, update custody trail |
| `retailer` | receive assigned shipments, accept or reject delivery handoff |
| `consumer` | verify public batch traceability without login |

## Stack

### Backend

- Laravel 12
- Laravel Sanctum
- MariaDB
- DOMPDF

### Frontend

- Flutter
- Dart

### Infrastructure

- Docker
- Docker Compose
- Nginx
- Google Compute Engine production deployment target
- Caddy automatic HTTPS
- Cloudflare DNS-only after GCP cutover
- Cloud Storage backups
- Brevo SMTP for email delivery
- GitHub Actions
- GitHub Container Registry
- Docker Hub for optional manual backend image publishing

## Architecture

```text
Flutter App / Browser
        |
        v
https://halaltrack.shiebindev.com
        |
        v
Cloudflare DNS-only
        |
        v
GCP static IPv4
        |
        v
 Caddy (HTTPS)
        |
        v
     Nginx
        |
        v
 Laravel API
        |
        v
    MariaDB  ---- daily backup ----> Cloud Storage
```

Production runs continuously on a Google Compute Engine VM in `asia-southeast1-b`. Cloudflare provides DNS only; HalalTrack no longer depends on a Cloudflare Tunnel or a developer computer remaining online.

Repository layout:

```text
FYP_project/
├── .github/
│   └── workflows/
├── backend/
│   └── halal_traceability_api/
├── deploy/
│   ├── compose/
│   ├── gcp/
│   └── README.md
├── frontend/
│   └── halal_traceability_app/
├── docker-compose.yml
└── docker-compose.dev.yml
```

## Current State

The project is demo-ready and the production backend is live on Google Compute Engine.

Implemented:

- role-based backend authorization
- partner approval workflow before login
- registration document handling
- public batch traceability view
- real checkpoint-based timeline rendering
- checkpoint-based route map rendering using OpenStreetMap tiles
- frozen-product temperature handling that avoids false alerts for normal cold-chain readings such as around `-18°C`
- legacy hash-only QR records are normalized into signed scan payloads for scanner compatibility
- lightweight admin reporting and certificate governance views
- drawer-based Gemini role assistant for `processor`, `logistics`, and `retailer`
- current-screen plus current-month AI context summaries through the backend proxy
- Brevo SMTP configuration and live email smoke test
- stable public API domain for phone and presentation testing
- hardened backend Docker image build that excludes `.env`, logs, cache, and uploaded runtime files
- manifest PDF export
- retailer manifest PDF access for held inventory
- QR payload parsing across app flows
- refreshed processor, logistics, and retailer dashboard UI for the FYP exhibition demo
- processor inventory scrolling fix for longer demo data lists
- Dockerized local backend stack
- backend CI, frontend CI, backend image build, and GCE CD workflow
- static production IPv4 with Cloudflare DNS-only routing
- Caddy-managed HTTPS in front of the internal Nginx and Laravel services
- private MariaDB networking with persistent Docker volumes
- daily database and uploaded-file backups to Cloud Storage
- GitHub OIDC, Workload Identity Federation, and IAP-based deployment without a stored GCP JSON key

Production status:

- public API: `https://halaltrack.shiebindev.com`
- compute zone: `asia-southeast1-b`
- deployment: immutable GHCR `sha-*` image through GitHub Actions
- availability: independent of the local development computer and Docker Desktop
- backups: scheduled daily at `02:00` Asia/Kuala Lumpur time with 14-day Cloud Storage retention
- monitoring: HTTPS uptime check on `/up`

Remaining release hardening:

- remove or tighten demo-only shortcuts before a real public launch
- continue periodic backup restore drills and credential rotation
- review dependency and security alerts before production releases

Important scope note:

- the current map is a real geographic map based on stored checkpoint coordinates
- it does not require Google Maps API keys
- it is not continuous live GPS streaming; route updates happen when checkpoints are submitted

## Quick Start

### 1. Run the Backend Locally

From the repository root:

```powershell
docker compose up -d --build
docker exec halaltrack_app php artisan migrate --force
```

For day-to-day backend code refresh without resetting the database:

```powershell
docker compose up -d --build app nginx
```

Local services:

- API: `http://127.0.0.1:8000`
- MariaDB host port: `3308`

Production API origin:

- API origin: `https://halaltrack.shiebindev.com`
- Public batches endpoint: `https://halaltrack.shiebindev.com/api/public/batches`

Data note:

- the current production database and migrated development volume contain the presentation demo accounts and route data
- a fresh MariaDB volume does not recreate the migrated demo dataset automatically; run the Laravel migrations, then seed or import the data required for that environment
- changing migrations or seed files does not update an existing database volume until the relevant migration, seeder, or import is executed

Optional bind-mount development mode:

```powershell
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d --build
```

### 2. Run the Flutter App

From `frontend/halal_traceability_app`:

```powershell
flutter pub get
flutter run
```

Android emulator API origin defaults to:

```text
http://10.0.2.2:8000
```

## Testing

Backend:

```powershell
cd backend/halal_traceability_api
php artisan test
```

Frontend:

```powershell
cd frontend/halal_traceability_app
flutter analyze
flutter test
```

Current local validation completed in this repository:

- backend `php artisan test` passes
- frontend `flutter analyze` passes
- frontend `flutter test` passes
- backend Docker image builds successfully
- backend Docker image has been hardened so committed images do not include the real `.env`, logs, cache, or uploaded storage files
- legacy QR payload compatibility and frozen cold-chain temperature thresholds are covered by backend tests
- retailer manifest PDF access is covered by backend tests
- live Docker backend, database, and seeded role flows have been smoke-tested successfully
- live Gemini assistant proxy flow has been smoke-tested successfully
- live Brevo SMTP delivery has been smoke-tested successfully

Business logic status:

- the core multi-role demo flows are implemented and locally runnable
- the GCE infrastructure migration and DNS cutover are complete
- remaining work is release hardening and ongoing operations, not the main FYP business workflows

## CI/CD

Current GitHub Actions workflows:

- [backend-ci.yml](.github/workflows/backend-ci.yml)
  Backend tests, Docker image build, Trivy SARIF/report artifact generation, and GHCR push on `main`
- [frontend-ci.yml](.github/workflows/frontend-ci.yml)
  Flutter analyze and test
- [cd.yml](.github/workflows/cd.yml)
  GCE deployment over IAP using Workload Identity Federation and exact GHCR image tags

Production deployment assets:

- [deploy/compose/docker-compose.prod.yml](deploy/compose/docker-compose.prod.yml)
- [deploy/README.md](deploy/README.md)
- [deploy/gcp/README.md](deploy/gcp/README.md)

Image publishing note:

- CI publishes the backend image to GHCR.
- Docker Hub can also be used manually by tagging the local image, for example `docker tag fyp_project-app:latest shiebin/fyp_project-app:latest`.
- The backend image receives application secrets only at runtime from the root-owned GCE `/opt/halaltrack/.env`; GitHub stores only the GHCR pull token.

## Demo Accounts

Demo accounts available in the migrated production dataset and current presentation environment:

- `admin@halalchain.my`
- `ali@processor.com`
- `driver@logistics.com`
- `manager@retailer.com`

Notes:

- public consumer traceability does not require login
- the migrated demo database includes checkpoint-rich shipment routes for the main demo accounts above
- credentials are managed outside this README and must not be committed
- local demo mode still includes limited shortcuts for testing speed
- production rollout should tighten or remove those bypasses

## Documentation

- [Google Compute Engine Deployment Runbook](deploy/gcp/README.md)
- [Deployment Assets Overview](deploy/README.md)
- [Backend Guide](backend/halal_traceability_api/README.md)
- [Flutter App Guide](frontend/halal_traceability_app/README.md)

## Notes

- Local backend runtime is Docker-based.
- Frontend development does not require Docker.
- Local development does not need a public tunnel. The production target is GCE plus Docker Compose, while Cloudflare remains DNS-only.
- Production deployment pulls immutable GHCR image tags through a WIF/IAP-authenticated GitHub Actions workflow.
- Sensitive values such as the production `.env`, database passwords, Brevo SMTP keys, Gemini API keys, and registry credentials must never be committed.
