# HalalTrack Frontend

Flutter mobile client for the HalalTrack platform.

This app is used by `admin`, `processor`, `logistics`, `retailer`, and public `consumer` flows. It connects to the Laravel backend, supports QR-based traceability, and provides role-specific dashboards for supply chain operations.

## Main Capabilities

- login and session handling
- role-based dashboard routing
- processor batch creation flow
- logistics QR scan and checkpoint submission
- retailer shipment acceptance workflow
- public consumer traceability lookup
- checkpoint-based shipment route maps for consumer, admin, and logistics detail views
- refreshed processor, logistics, and retailer dashboard layouts for the FYP exhibition demo
- processor inventory scrolling support for longer demo batch lists
- admin reporting, approvals, batch, incident, and editable profile workspaces
- bottom navigation for admin, processor, logistics, and retailer operational workspaces
- truth-based consumer verification status, debounced search, explicit retry states, and single-result QR scan handling
- session-scoped, cross-page Gemini operational assistant with authorized server-side data sources
- review dialogs for checkpoint, incident, acceptance, and rejection submissions
- retry, pull-to-refresh, last-updated, accessibility, and reduced-motion support in shared dashboard components
- biometric login activation from the login screen after one successful password login
- profile image and document-related UI flows

## Stack

- Flutter
- Dart
- `http`
- `mobile_scanner`
- `geolocator`
- `flutter_secure_storage`
- `flutter_map`
- `latlong2`

## Run Locally

From this directory:

```powershell
flutter pub get
flutter run
```

## API Configuration

The app reads its API origin from `lib/config.dart`.

Default behavior:

- Android emulator uses `http://10.0.2.2:8000`
- web and non-Android targets use `http://127.0.0.1:8000`

Override it when needed:

```powershell
flutter run --dart-define=API_ORIGIN=https://api.example.com
```

Stable production origin served from Google Compute Engine through Cloudflare DNS-only:

```powershell
flutter run --dart-define=API_ORIGIN=https://halaltrack.shiebindev.com
```

For a phone APK that connects to the production domain, build with:

```powershell
flutter build apk --release --dart-define=API_ORIGIN=https://halaltrack.shiebindev.com
```

Use `http://10.0.2.2:8000` only for Android emulator testing against the local Docker backend.

## Quality Checks

Analyze:

```powershell
flutter analyze
```

Run tests:

```powershell
flutter test
```

## Project Structure

```text
lib/
├── config.dart
├── main.dart
├── screens/
│   ├── dashboards/
│   └── ...
└── services/
    ├── auth_session_service.dart
    ├── location_service.dart
    ├── profile_image_service.dart
    └── qr_payload_service.dart
```

## Notes

- This app expects the backend API to be reachable and seeded for local demo flows.
- Public consumer traceability does not require login.
- The current shipment map uses OpenStreetMap tiles and stored checkpoint coordinates.
- The current map is not continuous background GPS streaming; it updates when checkpoints are recorded.
- The role assistant is not a direct frontend Gemini integration. The backend derives the authenticated role and builds authorized context from batches, routes, incoming shipments, inventory, checkpoints, and monthly summaries.
- Unsaved form context is allowlisted by the backend. Assistant responses are read-only and include source labels plus a refresh timestamp.
- Assistant conversation is kept only in memory for the current login session, survives page changes, and is cleared by New Chat, logout, or app-process termination.
- Email delivery is handled by the Laravel backend SMTP configuration, not by the Flutter app.
- If the backend container was rebuilt after assistant changes, restart the app session so the live API route and UI state stay aligned.
- Logistics route detail cards now truncate long checkpoint labels cleanly on smaller mobile screens.
- The processor inventory view supports scrolling when demo data contains many batches.
- Biometric login is enabled by ticking the option on the login screen and completing a successful login once; users do not need to configure it from inside the dashboard first.
- Password recovery uses an email-validated bottom sheet with request, error, loading, and success states.
- Operational dashboards place confirmed logout on the AppBar left and direct Profile access beside the Assistant icon on the right.
- Admin uses the same confirmed logout and direct Profile pattern, with pending approval and incident badges in its bottom navigation. The Assistant remains limited to processor, logistics, and retailer authorization contexts.
- Consumer verification is derived from the current public batch detail. A batch is labelled verified only when its halal status is compliant and its certificate is active; stale, unavailable, or concerning states are shown explicitly.
- The consumer screen does not claim to submit an issue report or perform blockchain verification because those backend capabilities are not currently implemented. It instead lets the user copy the batch ID for escalation.
- Production or phone-demo builds should point to the real backend origin with `--dart-define=API_ORIGIN=...`.

For broader project context, see the root [README](../../README.md).
