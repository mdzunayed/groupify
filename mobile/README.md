# Groupify — Flutter app

The Flutter client for Groupify. It talks to the existing NestJS backend in [`../backend`](../backend) over the same REST API
(see [`docs/03-api/openapi.json`](../docs/03-api/openapi.json)). The only backend addition so far is the optional ride title and
ride type ([ADR-061](../docs/01-architecture/architecture-decisions/ADR-061-ride-title-and-type.md)).

Screens follow [`design/Groupify app screens-page by page`](../design/Groupify%20app%20screens-page%20by%20page/).

| Design | Status |
|---|---|
| 01 Splash, 02 Onboarding | Done |
| 03 Login / OTP | Done (development username + password, test OTP `222222`); recovery of a deactivated account on development servers. See [Account tools](#account-tools) |
| 04 Home | Done |
| 05 Groups (My Communities) | Done; Discover shows "coming soon" |
| 07 Rides (Upcoming / My Rides / Past) | Done |
| 13 Profile | Done: profile picture in Settings (add, change, remove; JPEG or PNG up to 3 MB, cropped to a square by the backend); deactivate or delete the account in Settings on development servers; Saved Routes and Help show "coming soon" |
| 06 Community details | Done; members, announcements and member counts wait for backend support |
| 08 Create Ride, route planning | Done: title, ride type, date and time or "when the group is ready", destination and breakpoints |
| 09 Ride details | Done: overview, route, activity, join / leave / start / end; leaders can edit the route before the start |
| 10 Live ride | Done: dark map with the route, your shared trail and riders who share; location sharing you switch on; rider positions you choose to see; ride chat; leave and end. See [Live ride](#live-ride) |
| 11 PTT, 12 SOS | Next. Their buttons on the live ride say they are not available yet |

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

### Account tools

Deactivation, deletion requests and recovery use the backend's development and test routes
([docs/authentication-backend.md](../docs/authentication-backend.md)). The app hides them unless the build passes
`--dart-define=GROUPIFY_DEV_ACCOUNT_LIFECYCLE=true`; the backend needs `GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED=true`, and
`GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED=true` as well for deletion requests.

- **Settings → Deactivate account** asks for the password, then a code (`222222` in development). Every session ends and the
  data is kept. The log in screen then shows the recovery deadline the server returned.
- **Settings → Delete account** has its own password and code step. The account is deactivated now, and its personal data is
  erased after the 30-day recovery period, subject to the retention policy and legal holds. Nothing is erased when the request
  is accepted, and the screen says so.
- **Log in → Recover a deactivated account** restores the account within the recovery period. Recovery issues no session, so
  the rider logs in again with a new code.
- When the account is closed, or the app finds its session revoked when it starts, the phone also deletes the rows it kept for
  that account in encrypted storage (such as the key of an SOS that was not recorded yet). Rows of other accounts stay. If the
  app stops halfway, it finishes the cleanup at the next start.

### Live ride

The live ride screen follows the location ADRs ([ADR-030](../docs/01-architecture/architecture-decisions/ADR-030-ride-location-consent-boundary.md)
to [ADR-033](../docs/01-architecture/architecture-decisions/ADR-033-ride-scoped-last-known-locations.md)) and the chat ADRs
([ADR-039](../docs/01-architecture/architecture-decisions/ADR-039-development-ride-chat-flow.md),
[ADR-040](../docs/01-architecture/architecture-decisions/ADR-040-leader-ride-announcements.md),
[ADR-043](../docs/01-architecture/architecture-decisions/ADR-043-rider-chat-receipt-flow.md)):

- **Sharing starts only when the rider taps Share.** The app asks for location permission first; if it is refused, nothing is sent
  and no consent is granted. Then it grants ride consent and sends one point at a time (high accuracy, about every 10 s or 10 m,
  and a fresh reading after a minute without one). The card says whether it is waiting for a location or when the server last
  received a point. A failed upload stops sharing and withdraws consent; there is no offline queue.
- **Sharing stops** with Stop, when the screen closes, before Leave or End, and when the app leaves the foreground. If the server
  does not confirm the withdrawal, the card says so and offers a retry.
- **Other riders' positions load only after the rider turns them on** (the riders button or the Participants tab), every 15 s while
  the screen is open. They are cleared when turned off, when the app leaves the foreground and when a refresh fails. Riders show
  as a short code because the API has no names for them yet.
- **Distances are straight lines** (D9): to the next stop, to the destination, and the distance covered by your shared points. No
  ETA and no turn-by-turn instructions until a routing service is chosen.
- **Ride chat** loads when opened and refreshes every 10 s while open. Messages sent to the rider are acknowledged as delivered;
  "read" is sent only from "Mark displayed messages as read". An unclear send keeps the same key and text for Retry, so it cannot
  arrive twice. Leaders can post announcements.
- The screen stays awake while it is open. Android declares foreground location only; iOS asks "when in use" only.

## Check

```bash
flutter analyze
flutter test
```
