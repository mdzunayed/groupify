# ADR-066 — The Flutter app replaces the Expo app

**Status:** In review. On 2026-12-15 the owner chose Flutter on the existing NestJS backend, asked for the Expo app to be
removed once the Flutter app covered everything, and then chose to build the five Expo-only features first and remove Expo
after them. This supersedes the Expo/React Native direction of [ADR-001](ADR-001-client-stack.md) and replaces the app
checks of [ADR-017](ADR-017-ci.md). No backend or database change.

**Covered first.** Five features existed only in the Expo app and were built in Flutter before this change: the profile
picture (#14), account deactivation, deletion requests and recovery with on-phone cleanup (#15), locations that wait out
short outages and battery-saving location updates (#16, [ADR-064](ADR-064-flutter-location-outage-and-battery.md)), and
chat messages kept until the server confirms them (#17, [ADR-065](ADR-065-flutter-chat-drafts.md)). Three smaller Expo
behaviours move over with this change:

- The approved launcher icons (Android legacy, adaptive and themed, every iOS size, web favicon, install and maskable icons)
  and a launch screen with the Groupify lockup on the splash screen's ink colour, including the Android 12 system splash.
  `scripts/export-flutter-launch-assets.sh` resizes them from `assets/brand`; it draws nothing new.
- In a browser, the session token is kept in the tab's session storage, as the Expo web build did.
- The API address must be HTTPS. Debug and profile builds may also use plain HTTP to loopback or to `10.0.2.2` (the Android
  emulator's address for the computer, which the debug network security config already allowed). Addresses with a user
  name, password, query or fragment are refused. The Expo tests for this rule and for text contrast are ported to Flutter.

**Removed.** The Expo Router app (`src/`), `app.json`, the root `package.json` and `package-lock.json`, the ESLint, Jest and
TypeScript configuration, `tests/` (Node and Jest tests of the Expo code), `assets/expo.icon/` and `assets/images/` (the
Flutter app has its own copies in `mobile/assets/images`), `.env.example` (Expo public variables; the Flutter app takes
`--dart-define` values) and the Claude Code setting that enabled the Expo plugin. Kept: `assets/brand` and its export
script, `.nvmrc` (the backend's Node version), `design/` and `docs/`. The README, `AGENTS.md` and setup guides describe the
Flutter app; older documents that describe the Expo app say so at the top, and dated status entries are left as history.

**Differences from the Expo app that remain.** Phone storage uses `flutter_secure_storage` (Keychain, or values encrypted
with Android Keystore keys) instead of SQLCipher ([ADR-064](ADR-064-flutter-location-outage-and-battery.md),
[ADR-065](ADR-065-flutter-chat-drafts.md)). Maps use a raster tile template with `flutter_map` instead of a MapLibre style
URL; no provider is approved either way. The Android application ID is `com.groupify.groupify` (the Expo app used the
placeholder `com.anonymous.groupify`), so the two install as separate apps. EAS no longer applies; signing and store release
remain undecided.

**CI.** The backend job is unchanged apart from keying the npm cache to `backend/package-lock.json`. A new Flutter job
downloads the official Flutter 3.50.3 stable archive, checks it against the SHA-256 that Flutter publishes, turns off Flutter
and Dart analytics, gets the locked packages, and runs `flutter analyze`, `flutter test`, a release web build and a debug APK
build with Java 21. The Expo lint, typecheck, Jest and Android JavaScript bundle steps are gone. No third-party actions are
added. An iOS build would need macOS runners and is not part of CI.

**Open.** Physical-device checks of the Flutter app (location, Keystore and Keychain rows, launcher masks, themed icons, the
Android 12 splash), an iOS build check, release signing and store listings.

**Reversibility.** The Expo app stays in the git history (for example `main` at `045633a`). Bringing it back would mean
reverting this change and aligning its dependencies again.
