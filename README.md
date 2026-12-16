# Groupify

Groupify is a mobile-first app for motorcycle and bicycle communities to plan rides, share routes, and coordinate during an active ride, built for riders in Bangladesh first. This repository contains the Flutter app in [`mobile/`](mobile/README.md) and its NestJS backend in [`backend/`](backend/README.md). The project is under active development; [implementation status](docs/05-development/implementation-status.md) records the current scope and evidence. The earlier Expo app was removed once the Flutter app covered it ([ADR-066](docs/01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)).

Development sign-up and login use MongoDB accounts with a fixed test OTP `222222`. PostgreSQL/PostGIS owns community, ride, route, and location data. [Authentication setup](docs/authentication.md) explains the local services and API configuration.

## Get started

1. Start the local backend

   Use Node 26.13.0, as recorded in [.nvmrc](.nvmrc). Follow [authentication setup](docs/authentication.md) for MongoDB, PostgreSQL/PostGIS, Redis, migrations, and the API origin. On a Windows PC, use the [local web sign-up guide](docs/05-development/windows-local-web.md) to start all services and the app.

2. Start the app

   Install Flutter 3.50.3, then from `mobile/`:

   ```bash
   flutter pub get
   # Web (Chrome) on a fixed port, so the backend can allow the origin:
   flutter run -d chrome --web-port 5000 --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
   # Android emulator or USB phone (run `adb reverse tcp:3000 tcp:3000` first):
   flutter run --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
   ```

   The [Flutter app guide](mobile/README.md) covers the screens, build-time settings, map imagery, live ride, SOS, and PTT.

Screens follow the designs in [design/Groupify app screens-page by page](design/Groupify%20app%20screens-page%20by%20page/). Values the backend does not provide yet are shown as missing, never invented. Debug builds may call a loopback HTTP API; release builds need a trusted HTTPS origin. Location, map, and encrypted storage features still need checks on physical Android and iOS devices.

## Verify the project

```bash
cd mobile && flutter analyze && flutter test
cd backend && npm ci && npm test
```

`npm run test:integration:docker` in `backend/` runs the integration suite against disposable PostGIS, Redis, and MongoDB containers. The GitHub Actions workflow runs the backend tests, a backend image smoke test, and that integration suite, and for the Flutter app runs analyze, tests, a web build, and an Android debug APK build. Recent results and review branches are recorded in [implementation status](docs/05-development/implementation-status.md); passing CI does not mean a phase is accepted or a physical device has been validated.

A NestJS backend foundation with PostGIS/Redis, opt-in development identity/account authorization, account bootstrap, self-profile text APIs and internal community boundaries is documented in [backend/README.md](backend/README.md). Production identity, complete profiles, public community/ride workflows and deployment remain unfinished.
