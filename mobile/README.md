# Groupify — Flutter app

The Flutter client for Groupify. It talks to the existing NestJS backend in [`../backend`](../backend) over the same REST API
(see [`docs/03-api/openapi.json`](../docs/03-api/openapi.json)). The only backend addition so far is the optional ride title and
ride type ([ADR-061](../docs/01-architecture/architecture-decisions/ADR-061-ride-title-and-type.md)).

Screens follow [`design/Groupify app screens-page by page`](../design/Groupify%20app%20screens-page%20by%20page/).

| Design | Status |
|---|---|
| 01 Splash, 02 Onboarding | Done |
| 03 Login / OTP | Done (development username + password, test OTP `222222`) |
| 04 Home | Done |
| 05 Groups (My Communities) | Done; Discover shows "coming soon" |
| 07 Rides (Upcoming / My Rides / Past) | Done |
| 13 Profile | Done; Saved Routes and Help show "coming soon" |
| 06 Community details | Done; members, announcements and member counts wait for backend support |
| 08 Create Ride, route planning | Done: title, ride type, date and time or "when the group is ready", destination and breakpoints |
| 09 Ride details | Done: overview, route, activity, join / leave / start / end; leaders can edit the route before the start |
| 10 Live ride, 11 PTT, 12 SOS | Next |

Values the backend does not provide yet (member counts, participant counts, distance) are shown as missing, never invented.
When the backend cannot be reached, each section shows a small inline notice with Retry and the page keeps its layout.

## Run

1. Start the backend as described in [docs/authentication.md](../docs/authentication.md) (`GROUPIFY_DEV_AUTH_ENABLED=true`, `NODE_ENV=development`).
   For Flutter web, add the web origin to `GROUPIFY_DEV_WEB_ORIGINS`, for example `http://localhost:5000`.
2. From this folder:

```bash
flutter pub get
# Web (Chrome), fixed port so the backend can allow the origin:
flutter run -d chrome --web-port 5000 --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
# Android emulator or USB device (run `adb reverse tcp:3000 tcp:3000` first):
flutter run --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
```

Debug builds default to `http://127.0.0.1:3000` when `GROUPIFY_API_URL` is not set. Release builds need a trusted HTTPS origin.

### Map imagery

No map provider is approved yet ([ADR-005](../docs/01-architecture/architecture-decisions/ADR-005-mapping.md),
[ADR-029](../docs/01-architecture/architecture-decisions/ADR-029-map-renderer-foundation.md)), so by default route planning draws a
plain coordinate canvas, makes no tile request, and leaders add stops by pasting coordinates. To try a provider you are licensed
to use, pass its raster tile template and the attribution it requires:

```bash
flutter run --dart-define=GROUPIFY_MAP_TILE_URL=https://tiles.example.com/{z}/{x}/{y}.png \
  --dart-define=GROUPIFY_MAP_ATTRIBUTION="© Example Maps"
```

The map then accepts taps to place the destination and breakpoints. The value ships inside the app, so never put a private key
in it. Distances everywhere are straight lines between stops, not road distances.

## Check

```bash
flutter analyze
flutter test
```
