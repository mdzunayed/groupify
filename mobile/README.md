# Groupify — Flutter app

The Flutter client for Groupify. It talks to the existing NestJS backend in [`../backend`](../backend) over the same REST API
(see [`docs/03-api/openapi.json`](../docs/03-api/openapi.json)). The only backend addition so far is the optional ride title and
ride type ([ADR-061](../docs/01-architecture/architecture-decisions/ADR-061-ride-title-and-type.md)).

Screens follow [`design/Groupify app screens-page by page`](../design/Groupify%20app%20screens-page%20by%20page/).

| Design | Status |
|---|---|
| 01 Splash, 02 Onboarding | Done |
| 03 Login / OTP | Done: phone number + code first, username + password one tap away (development servers send no SMS; every code is `222222`, [ADR-084](../docs/01-architecture/architecture-decisions/ADR-084-phone-sign-in.md)); recovery of a deactivated account on development servers. See [Account tools](#account-tools) |
| 04 Home | Done: Community Activity and the bell's Activity list show rides planned, started and ended and announcements across your communities; the bell has a dot for anything new since you last looked on this phone |
| 05 Groups (My Communities) | Done: Discover lists public communities to search and join ([ADR-083](../docs/01-architecture/architecture-decisions/ADR-083-public-communities.md)) |
| 07 Rides (Upcoming / My Rides / Past) | Done |
| 13 Profile | Done: profile picture in Settings (add, change, remove; JPEG or PNG up to 3 MB, cropped to a square by the backend); deactivate or delete the account in Settings on development servers; Saved Routes; Help & Support explains how rides, location, SOS and push-to-talk work |
| 06 Community details | Done; members, announcements and member counts wait for backend support |
| 08 Create Ride, route planning | Done: title, ride type, date and time or "when the group is ready", destination and breakpoints |
| 09 Ride details | Done: overview, route, activity, join / leave / start / end; leaders can edit the route before the start |
| 10 Live ride | Done: dark map with the route, your shared trail and riders who share; location sharing you switch on, which waits out a short outage and saves battery while you are stopped; rider positions you choose to see; ride chat that keeps unsent messages until the server confirms them; leave and end. See [Live ride](#live-ride) |
| 12 SOS | Done: confirm step, SOS Activated screen with confirmed status only, "I'm safe · Cancel SOS" for the sender, red banner and map marker on the live ride, Resolve for Leaders and Co-leaders. See [SOS](#sos) |
| 11 PTT | Floor control only, no voice yet: who has the floor, Tap to talk / Tap to stop, Leaders and Co-leaders can interrupt a Member. A development preview. See [PTT](#ptt) |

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

Map tiles come from Geoapify's free plan
([ADR-067](../docs/01-architecture/architecture-decisions/ADR-067-geoapify-map-tiles.md)): a light style on the route
planning map and a dark one on the live ride. Pass the Groupify project's app key from
[Geoapify](https://myprojects.geoapify.com/) when you build or run:

```bash
flutter run -d chrome --web-port 5000 --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000 \
  --dart-define=GROUPIFY_GEOAPIFY_KEY=<app key>
```

Phones and browsers ask Geoapify for tiles themselves, so this key ships inside the app, like any map key. Give the app its
own key and keep any key meant for a server out of the app, restrict the app key in the Geoapify project (an HTTP Origin
filter with the web app's address once it is hosted), and never commit a key. Without a key the maps draw a plain coordinate canvas and make no tile request, and leaders add stops by entering
coordinates.

With tiles, leaders tap the map to place the destination and breakpoints, or search for a place: the planner uses
Geoapify's address autocomplete with the same key, limited to Bangladesh and ranked from the middle of the map
([ADR-068](../docs/01-architecture/architecture-decisions/ADR-068-geoapify-place-search.md)). It waits for three characters
and a short pause in typing, because each search costs one of the free plan's daily credits, and what the leader types goes
to Geoapify. A picked place also names the stop, and a tap on a stop in the list names or renames it; the server keeps the
names with the route ([ADR-069](../docs/01-architecture/architecture-decisions/ADR-069-route-stop-names.md)). Each map
shows the credits Geoapify's free plan, OpenMapTiles and OpenStreetMap ask for, then folds them into an (i) button after
five seconds.

With the same key, the planner asks Geoapify's Routing API for the road between each pair of consecutive stops, for a
motorcycle or a bicycle from the ride type, and the server saves it with the route
([ADR-070](../docs/01-architecture/architecture-decisions/ADR-070-road-routes.md)). It asks once editing pauses for
0.6 seconds, one leg at a time and each leg once while the screen is open, because every leg costs one of the free plan's
daily credits. Ride Details and the live map then draw the saved road and give distances along it; without a road (no key,
no connection or no road found) stops are joined by straight lines and distances say so.

### Account tools

Deactivation, deletion requests and recovery use the backend's development and test routes
([docs/authentication-backend.md](../docs/authentication-backend.md)). The app hides them unless the build passes
`--dart-define=GROUPIFY_DEV_ACCOUNT_LIFECYCLE=true`; the backend needs `GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED=true`, and
`GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED=true` as well for deletion requests.

- **Settings → Add phone number** adds a number with a code, so the rider can log in with it. It needs no lifecycle flag.
- **Settings → Deactivate account** asks for the password, then a code (`222222` in development). An account made with a
  phone number has no password, so the code goes to its phone instead. Every session ends and the
  data is kept. The log in screen then shows the recovery deadline the server returned.
- **Settings → Delete account** has its own password and code step. The account is deactivated now, and its personal data is
  erased after the 30-day recovery period, subject to the retention policy and legal holds. Nothing is erased when the request
  is accepted, and the screen says so.
- **Log in → Recover a deactivated account** restores the account within the recovery period, by phone number or by
  username and password. Recovery issues no session, so
  the rider logs in again with a new code.
- When the account is closed, or the app finds its session revoked when it starts, the phone also deletes the rows it kept for
  that account in encrypted storage (such as the key of an SOS that was not recorded yet). Rows of other accounts stay. If the
  app stops halfway, it finishes the cleanup at the next start.

### Live ride

The live ride screen follows the location ADRs ([ADR-030](../docs/01-architecture/architecture-decisions/ADR-030-ride-location-consent-boundary.md)
to [ADR-035](../docs/01-architecture/architecture-decisions/ADR-035-adaptive-foreground-location-policy.md), and
[ADR-064](../docs/01-architecture/architecture-decisions/ADR-064-flutter-location-outage-and-battery.md) for this app) and the chat ADRs
([ADR-039](../docs/01-architecture/architecture-decisions/ADR-039-development-ride-chat-flow.md),
[ADR-040](../docs/01-architecture/architecture-decisions/ADR-040-leader-ride-announcements.md),
[ADR-043](../docs/01-architecture/architecture-decisions/ADR-043-rider-chat-receipt-flow.md)):

- **Sharing starts only when the rider taps Share.** The app asks for location permission first; if it is refused, nothing is sent
  and no consent is granted. Then it grants ride consent. Each location is saved on the phone (encrypted: Android Keystore, iOS
  Keychain on this device only) before it is sent, sent oldest first, and removed once the server stores it: at most one every 9 s
  (high accuracy, about every 10 s or 10 m, and a fresh reading after a minute without one). The card says whether it is waiting
  for a location or when the server last received a point.
- **When Groupify cannot be reached**, location pauses and the card shows how many locations wait. They are tried again every 15 s,
  or at once with Try now, for up to 5 minutes, each with the same id so the server keeps one copy; then sharing carries on. After
  5 minutes, or on Stop, they are deleted and consent is withdrawn. Any other refusal stops sharing and withdraws consent. If the
  app was closed unexpectedly, the next Share sends what was left, unless consent was withdrawn in the meantime. In the web app
  waiting locations are kept in memory only.
- **Battery saving.** After three slow, accurate readings (0.5 m/s or less) the phone switches to balanced accuracy and about one
  location a minute, and the card says so. Moving again, or a check after 3 minutes, switches back to full accuracy.
- **Sharing stops** with Stop, when the screen closes, before Leave or End, and when the app leaves the foreground. If the server
  does not confirm the withdrawal, the card says so and offers a retry.
- **Other riders' positions load only after the rider turns them on** (the riders button or the Participants tab), every 15 s while
  the screen is open. They are cleared when turned off, when the app leaves the foreground and when a refresh fails. Riders show
  by the name from their own profile, which only members of the same community see
  ([ADR-073](../docs/01-architecture/architecture-decisions/ADR-073-member-names.md)); a rider without saved details shows as a
  short code.
- **Distances follow the planned road** when the route has one
  ([ADR-071](../docs/01-architecture/architecture-decisions/ADR-071-live-road-distances.md)): the next stop and Remaining are
  measured along it from the point on it closest to you. More than 250 m from the road, or where it passes you twice and your
  direction is not clear yet, and on routes without a road, they are straight lines and say so. Covered adds up the straight
  lines between your shared points. No ETA and no turn-by-turn instructions (D9).
- **Ride chat** loads when opened and refreshes every 10 s while open. Messages sent to the rider are acknowledged as delivered;
  "read" is sent only from "Mark displayed messages as read". Leaders can post announcements.
- **Messages you write are saved on the phone first** (encrypted, like waiting locations) and stay there until the server
  confirms them, also across app restarts. They go out oldest first, so the group sees them in order. An unclear send keeps the
  same key and text, so it cannot arrive twice, and is tried again while chat is open (after 15, 30, 60, then every 120 s) or with
  Retry. A refused message waits for you to retry or discard it. The chat entries show how many are unsent. When the ride ends or
  you leave it, unsent messages are deleted and the app says how many. In the web app they are kept only while the page is open.
  See [ADR-065](../docs/01-architecture/architecture-decisions/ADR-065-flutter-chat-drafts.md).
- The screen stays awake while it is open. Android declares foreground location only; iOS asks "when in use" only.

### SOS

SOS follows the SOS ADRs ([ADR-053](../docs/01-architecture/architecture-decisions/ADR-053-active-sos-status-read.md) to
[ADR-058](../docs/01-architecture/architecture-decisions/ADR-058-android-sos-queue.md),
[ADR-060](../docs/01-architecture/architecture-decisions/ADR-060-sos-foreground-receipt-summary.md)) and
[ADR-062](../docs/01-architecture/architecture-decisions/ADR-062-flutter-sos-flow.md) for this app:

- **The SOS button asks first.** The sheet says who sees it, whether a location will be attached, and that it is not an emergency
  call. The Home screen's SOS tile opens the live ride and asks the same question.
- **Saved before it is sent.** The request key is written to encrypted storage (Android Keystore, iOS Keychain on this device only)
  and removed once the server records it. A try without a clear answer repeats with the same key every 10 s while the live ride
  is open, and again when it reopens, so the server records one SOS. A refusal stops automatic tries; the rider can try again or
  stop sending. If the phone cannot save it, nothing is sent and the screen says so. In the web app the key is kept in memory
  only, so the screen asks the rider to keep the page open.
- **The SOS Activated screen (12) shows confirmed status only:** recorded by the server (with the time), "Shown on N of M riders'
  apps" from the app acknowledgement counts (checked every 10 s while the screen is open), and whether a last shared location was
  attached. There is no "Ride leader alerted" line, because the API cannot report a Leader's acknowledgement. While the SOS
  is active, the rider who sent it can tap **I'm safe · Cancel SOS**, which asks first and then resolves it for everyone
  ([ADR-079](../docs/01-architecture/architecture-decisions/ADR-079-sos-self-resolve.md)). **Close** leaves it active until
  the rider marks themselves safe or a Leader or Co-leader resolves it.
- **On the live ride**, unresolved SOS are checked every 10 s while the screen is open and cleared when the app leaves the
  foreground or a check fails. A red banner above the sheet shows them; another rider's SOS also appears on the map at its
  last-known point. The app acknowledges an SOS meant for this rider once it shows it. Leaders and Co-leaders can resolve an SOS
  after a confirmation; if the result is unclear, the SOS is checked again before another try.

### PTT

No voice service is chosen yet (OD-06), so the PTT screen (11) is floor control only
([ADR-063](../docs/01-architecture/architecture-decisions/ADR-063-ptt-floor-control-http.md)). It says "Voice not connected —
floor control only" and never shows a connected count, a waveform or a microphone prompt.

- **Tap to talk, tap to stop (D3).** One rider at a time has the floor. The screen shows who has it, their role and since when.
- **Leaders and Co-leaders can interrupt a Member** ("Interrupt and talk"); the Member then sees "Interrupted by Leader". Peers
  do not interrupt each other.
- **The floor goes back** when the rider taps Tap to stop, closes the screen or leaves the app. If the app restarted while the
  rider had the floor, the screen says so and Tap to stop gives it back.
- While the screen is open it checks who has the floor every 2 s, a few hundred bytes each time; nothing runs in the background.
- It is a development preview: debug and profile builds show it; a release build needs
  `--dart-define=GROUPIFY_PTT_FLOOR_CONTROL=true`. Otherwise the PTT button explains that voice is not available yet.

### App icon and launch screen

The launcher icons (Android, including the adaptive and themed icon, iOS and web) are the approved Groupify mark from
[`assets/brand`](../assets/brand/README.md). Until the first frame, Android and iOS show the Groupify lockup on the splash
screen's dark ink colour. `scripts/export-flutter-launch-assets.sh` regenerates them from the brand exports.

## Check

```bash
flutter analyze
flutter test
```
