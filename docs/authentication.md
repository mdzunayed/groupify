# Local account authentication

Groupify now has its own username/password sign-up and login backed by a separate MongoDB database. The app asks for a name, username, and password at registration, then verifies the account with the fixed **test OTP `222222`**. Existing users enter username and password, then the same test OTP. A challenge expires after five minutes and allows at most five wrong attempts. The backend also limits authentication traffic per observed network address and password attempts per username; the app displays a fixed wait message for HTTP 429. Successful verification creates a random, revocable seven-day bearer session. The backend stores a salted scrypt password hash and a SHA-256 session-token hash, not the password or bearer token.

This is a **development/test flow**. Set `GROUPIFY_DEV_AUTH_ENABLED=true` and `NODE_ENV=development` (or `test`) on the backend. Authentication fails closed in production. The fixed OTP is not sent by SMS or email. Replace it with a delivered, per-challenge code and add operational abuse controls before production use.

## Local setup

1. Start PostgreSQL/PostGIS, Redis, and MongoDB with `cd backend && POSTGRES_PASSWORD=<local-password> docker compose up -d --wait`.
2. Configure the backend from [backend/.env.example](../backend/.env.example): `DATABASE_URL`, `REDIS_URL`, `MONGODB_URI=mongodb://127.0.0.1:27017`, `MONGODB_DATABASE=groupify_auth`, `GROUPIFY_DEV_AUTH_ENABLED=true`, and `NODE_ENV=development`. Keep the Mongo URI on the server.
3. Apply the PostgreSQL migrations with `cd backend && npm run migrate:up`, then start the backend with `npm start` after `npm run build`.
4. Set `EXPO_PUBLIC_GROUPIFY_API_URL` in the app environment to the API origin. Expo web and Android development builds on the same PC may use `http://127.0.0.1:3000`; only loopback HTTP is allowed there (see [Android emulator with the local API](05-development/windows-local-web.md#android-emulator-with-the-local-api)). iOS and production require a trusted HTTPS origin. Configure exact development browser origins on the backend with `GROUPIFY_DEV_WEB_ORIGINS`.
5. Start Expo, create an account, and enter `222222`. Sign out, log in with the same username/password, and enter `222222` again.

For PowerShell commands matching the default Expo web port, see [Windows local web sign-up](05-development/windows-local-web.md). Keep the fixed-OTP backend on loopback; a public tunnel would expose this test login to others. Native devices need a private trusted HTTPS development endpoint.

MongoDB owns authentication account documents and sessions. PostgreSQL/PostGIS continues to own mapped app accounts, community membership, rides, routes, chat, and locations. The first protected product operation bootstraps the Mongo identity into the existing PostgreSQL account mapping. Previously created Clerk identities do not automatically map to the new login; use a new local account in this development flow. No Clerk key is needed.

Native tokens use Expo SecureStore; browser tokens use tab session storage. The app checks the stored token with `/v1/auth/session` before opening protected routes and revokes it through `/v1/auth/logout` on sign out. If the session service is temporarily unreachable, protected routes stay closed and the stored token is retained for an explicit retry. A confirmed 401 clears it. See [backend authentication](authentication-backend.md) and the [OpenAPI contract](03-api/openapi.json).
