# Run Groupify sign-up on Windows

The Flutter web app at `http://localhost:5000` is only the app. Registration also needs
the NestJS API, PostgreSQL/PostGIS, Redis and MongoDB. Without a usable API address, the
app says **This build is not connected to a Groupify service.**

These commands are for **PowerShell on the same Windows PC as the browser**. Install
Node.js 26.13.0, Docker Desktop with its WSL 2 backend, Flutter 3.50.3 and Chrome
first. Run `npm ci` in `backend` and `flutter pub get` in `mobile`. Keep the code on
the current review branch until it is merged into `main`.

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
$env:GROUPIFY_DEV_WEB_ORIGINS = "http://localhost:5000,http://127.0.0.1:5000"
npm run migrate:up
npm run build
npm start
```

Leave that terminal running. In another terminal, check
`http://127.0.0.1:3000/health/ready`; it should return `{"status":"ok"}`.
If it returns 503, check Docker health, the environment variables and migrations.
Docker volumes keep local data between runs. Keep the same local PostgreSQL
password when restarting an existing volume.

## Terminal 2: start the Flutter web app with the API address

From the repository root:

```powershell
cd mobile
flutter run -d chrome --web-port 5000 --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
```

Flutter opens Chrome at `http://localhost:5000`. Stop an app already running on that
port first. Enter a name, a username of 3–32 letters, digits or underscores (starting
with a letter), and a password of 10–128 characters. Enter the development test OTP
`222222` on the next screen. The browser keeps the session for that tab only.

## Android emulator with the local API

With Terminal 1 running and an Android emulator (or USB-connected phone) attached,
forward the device's port 3000 to this PC, then start a debug build with the same
loopback address:

```powershell
adb reverse tcp:3000 tcp:3000
cd mobile
flutter run --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
```

`adb reverse` keeps the traffic on the USB/emulator link; nothing listens on the
network. Repeat it after restarting the emulator. Debug builds allow cleartext HTTP
only to loopback and the emulator's host address `10.0.2.2`; release builds and
`NODE_ENV=production` reject it.

The HTTP API exception works only for **those local addresses in debug and profile
builds**. Release builds require HTTPS, and the app refuses any other address. The
API listens on `127.0.0.1`; do not expose this fixed-OTP development service
publicly. If you use a different web port, change `GROUPIFY_DEV_WEB_ORIGINS` to match
its exact browser origin and restart the API.

For local browser testing, no Clerk configuration is needed. MongoDB holds
authentication accounts; PostgreSQL/PostGIS continues to hold rides and
location data. For native device testing, use a private trusted HTTPS API and
a debug build.

For optional development account deactivation/recovery, set
`$env:GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED = "true"` in Terminal 1 before starting
the API, and add `--dart-define=GROUPIFY_DEV_ACCOUNT_LIFECYCLE=true` to the
`flutter run` command in Terminal 2. Settings then offers Deactivate account and
Delete account, and the log in screen offers recovery. Both require the password
and test code `222222`; deactivation retains data. To exercise the separate deletion
request, also set `$env:GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED = "true"` in Terminal 1.
The deletion response reports a pending 30-day cycle, not completed erasure.
Open a third PowerShell terminal in `backend`, set the same database, MongoDB,
identity and lifecycle environment variables, then run `npm run account:maintenance`
under supervision. For one manual pass set
`$env:GROUPIFY_ACCOUNT_MAINTENANCE_ONCE = "true"` before the command. Read its JSON
cycle result and resolve blocked/failed jobs; this local setup has no installed
Windows scheduled task or backup restore gate.
