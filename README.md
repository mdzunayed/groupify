# Groupify

Groupify is a mobile-first app for motorcycle and bicycle communities to plan rides, share routes, and coordinate during an active ride. This repository contains the Expo app and a NestJS backend. The project is under active development; [implementation status](docs/05-development/implementation-status.md) records the current scope and evidence.

Development sign-up and login use MongoDB accounts with a fixed test OTP `222222`. PostgreSQL/PostGIS owns community, ride, route, and location data. [Authentication setup](docs/authentication.md) explains the local services and API configuration.

## Get started

1. Install dependencies

   Use Node 26.13.0, as recorded in [.nvmrc](.nvmrc), then run:

   ```bash
   npm ci
   ```

2. Configure and start the local backend

   Follow [authentication setup](docs/authentication.md) for MongoDB, PostgreSQL/PostGIS, Redis, migrations, and the API origin.

   On a Windows PC, use the [local web sign-up guide](docs/05-development/windows-local-web.md) to start all services and set the Expo API address.

3. Start the app

   ```bash
   EXPO_NO_TELEMETRY=1 npm run start
   ```

Expo Router screens live in `src/app`. The authenticated Home screen shows current communities; Rides and Profile load their data when opened. Native location, map, and encrypted queue features require an Android development build and device verification.

The app uses a MongoDB-backed development account login with username, password, and test OTP `222222`. Configure `EXPO_PUBLIC_GROUPIFY_API_URL` and the server-side MongoDB settings. Expo web and Android development builds on the same PC may call a loopback HTTP API; iOS and production still require HTTPS. See [authentication setup](docs/authentication.md). The fixed OTP is enabled only in development/test.
The rider-details screen uses the same configured API address. It loads the saved text profile when opened and starts a new profile with the account name. See [the profile client guide](docs/05-development/profile-client.md) for scope and validation limits.

The signed-in Rides screen supports the development community and ride workflows described in [the ride contract](docs/03-api/development-rides.md). The [Phase 8 map preview](docs/05-development/map-route-foundation.md) displays saved waypoints on an Android development build. It uses a bundled coordinate background by default. A licensed public HTTPS map style can be configured through `EXPO_PUBLIC_GROUPIFY_MAP_STYLE_URL` after provider review; no provider key or tile source is bundled.

## Verify the project

```bash
npm run check
```

This runs lint, TypeScript checking, and the existing automated tests. The navigation tests mock authentication; the backend integration suite exercises a disposable MongoDB instance and PostgreSQL account mapping. See the [development foundation](docs/05-development/foundation.md) for environment, build, and secrets boundaries.

For an Android JavaScript and asset bundle, run `npm run bundle:android`. This does not produce an installable APK or validate native device behavior.

A NestJS backend foundation with PostGIS/Redis, opt-in development identity/account authorization, account bootstrap, self-profile text APIs and internal community boundaries is documented in [backend/README.md](backend/README.md). Production identity, complete profiles, public community/ride workflows and deployment remain unfinished.

The GitHub Actions workflow verifies locked installs, app/backend checks, actual PostGIS/Redis integration and Android JavaScript export. Recent results and review branches are recorded in [implementation status](docs/05-development/implementation-status.md); passing CI does not mean a phase is accepted or a physical device has been validated.

### Other setup steps

- To set up ESLint for linting, run `npx expo lint`, or follow our guide on ["Using ESLint and Prettier"](https://docs.expo.dev/guides/using-eslint/)
- Learn more about the TypeScript setup in this template in our guide on ["Using TypeScript"](https://docs.expo.dev/guides/typescript/)

## Learn more

To learn more about developing your project with Expo, look at the following resources:

- [Expo documentation](https://docs.expo.dev/): Learn fundamentals, or go into advanced topics with our [guides](https://docs.expo.dev/guides).
- [Learn Expo tutorial](https://docs.expo.dev/tutorial/introduction/): Follow a step-by-step tutorial where you'll create a project that runs on Android, iOS, and the web.

## Join the community

Join our community of developers creating universal apps.

- [Expo on GitHub](https://github.com/expo/expo): View our open source platform and contribute.
- [Discord community](https://chat.expo.dev): Chat with Expo users and ask questions.
