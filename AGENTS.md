Groupify is a Flutter app (`mobile/`) on a NestJS backend (`backend/`), built for riders in Bangladesh first. The earlier
Expo app was removed once the Flutter app covered it
([ADR-066](docs/01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)).

## Flutter app (`mobile/`)

Flutter 3.50.3 with Dart 3.14; CI installs exactly this version. From `mobile/`:

```bash
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000   # see mobile/README.md for web and Android
```

- Screens follow `design/Groupify app screens-page by page`, one screen at a time.
- Never show invented numbers. When the backend has no data, show "—" or "Coming soon".
- The Android and iOS projects in `mobile/android` and `mobile/ios` are checked in and edited directly. App icons and launch
  screens come from `assets/brand` through `scripts/export-flutter-launch-assets.sh`.
- Build-time settings are `--dart-define` values (`mobile/lib/config.dart`); they ship inside the app, so never put a secret
  in one.
- Map tiles, place search and road routes come from Geoapify's free plan
  ([ADR-067](docs/01-architecture/architecture-decisions/ADR-067-geoapify-map-tiles.md),
  [ADR-068](docs/01-architecture/architecture-decisions/ADR-068-geoapify-place-search.md),
  [ADR-070](docs/01-architecture/architecture-decisions/ADR-070-road-routes.md)).
  `GROUPIFY_GEOAPIFY_KEY` is the app's own map key, which ships inside the app like any map key and is restricted in the
  Geoapify project; never put a server key in the app, and never commit a key.

## Backend (`backend/`)

Node from `.nvmrc`. From `backend/`: `npm ci`, `npm test`, and `npm run test:integration:docker` for PostGIS, Redis and
MongoDB. Setup is in `docs/authentication.md` and `backend/README.md`.

## Rules

- Run `flutter analyze` and `flutter test` (and the backend tests for backend changes) before calling work done.
- Ask the owner before choosing a paid or outside service (maps, voice, login codes), changing the database, or removing a
  feature.
