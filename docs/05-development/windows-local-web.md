# Run Groupify sign-up on Windows

The Expo page at `http://localhost:8081` is only the app. Registration also needs the
NestJS API, PostgreSQL/PostGIS, Redis and MongoDB. Without an API address, the app
shows **Sign-in is unavailable** before asking for a password.

These commands are for **PowerShell on the same Windows PC as the browser**. Install
Node.js 26.13.0 and Docker Desktop with its WSL 2 backend first. Run `npm ci` in
the repository root and again in `backend`. Keep the code on the current review
branch until it is merged into `main`.

## Terminal 1: start the local API

From the repository root:

```powershell
cd backend
$env:POSTGRES_PASSWORD = "groupify_local_dev_only"
docker compose up -d --wait
$env:NODE_ENV = "development"
$env:GROUPIFY_DEV_AUTH_ENABLED = "true"
$env:DATABASE_URL = "postgresql://groupify:groupify_local_dev_only@127.0.0.1:5432/groupify"
$env:REDIS_URL = "redis://127.0.0.1:6379"
$env:MONGODB_URI = "mongodb://127.0.0.1:27017"
$env:MONGODB_DATABASE = "groupify_local"
$env:GROUPIFY_DEV_WEB_ORIGINS = "http://localhost:8081,http://127.0.0.1:8081"
npm run migrate:up
npm run build
npm start
```

Leave that terminal running. In another terminal, check
`http://127.0.0.1:3000/health/ready`; it should return `{"status":"ok"}`.
If it returns 503, check Docker health, the environment variables and migrations.
Docker volumes keep local data between runs. Keep the same local PostgreSQL
password when restarting an existing volume.

## Terminal 2: start Expo web with the API address

From the repository root:

```powershell
$env:EXPO_PUBLIC_GROUPIFY_API_URL = "http://127.0.0.1:3000"
npm run web -- --port 8081
```

Stop an already running Expo server before this command. Reload
`http://localhost:8081`. Enter a name, a username of 3–32 letters, digits or
underscores (starting with a letter), and a password of 10–128 characters.
Enter the development test OTP `222222` on the next screen.

## Android emulator with the local API

With Terminal 1 running and an Android emulator (or USB-connected phone) attached,
forward the device's port 3000 to this PC, then start the development build with the
same loopback address:

```powershell
adb reverse tcp:3000 tcp:3000
$env:EXPO_PUBLIC_GROUPIFY_API_URL = "http://127.0.0.1:3000"
npx expo run:android
```

`adb reverse` keeps the traffic on the USB/emulator link; nothing listens on the
network. Repeat it after restarting the emulator. Debug builds already allow
cleartext HTTP; release builds and `NODE_ENV=production` reject it. After the first
build, `npx expo start` with the same environment variable is enough.

The HTTP API exception works only for **loopback addresses in Expo web and Android
development builds**. iOS and production builds still require HTTPS. The API listens
on `127.0.0.1`; do not expose this fixed-OTP development service publicly. If
Expo uses a different web port, change `GROUPIFY_DEV_WEB_ORIGINS` to match its
exact browser origin and restart the API.

For local browser testing, no Clerk configuration is needed. MongoDB holds
authentication accounts; PostgreSQL/PostGIS continues to hold rides and
location data. For native device testing, use a private trusted HTTPS API and
an Android development build.

For optional development account deactivation/recovery, set
`$env:GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED = "true"` in Terminal 1 and
`$env:EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED = "true"` in Terminal 2
before starting each process. The Profile screen then offers deactivation and
the login screen offers recovery. Both require the password and test code
`222222`; deactivation retains data. To exercise the separate deletion request,
also set `$env:GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED = "true"` in Terminal 1 and
`$env:EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED = "true"` in Terminal 2.
The deletion response reports a pending 30-day cycle, not completed erasure.
Open a third PowerShell terminal in `backend`, set the same database, MongoDB,
identity and lifecycle environment variables, then run `npm run account:maintenance`
under supervision. For one manual pass set
`$env:GROUPIFY_ACCOUNT_MAINTENANCE_ONCE = "true"` before the command. Read its JSON
cycle result and resolve blocked/failed jobs; this local setup has no installed
Windows scheduled task or backup restore gate.
