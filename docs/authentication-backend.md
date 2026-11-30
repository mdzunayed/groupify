# MongoDB development authentication

The backend serves `POST /v1/auth/register`, `POST /v1/auth/login`, `POST /v1/auth/verify`, `GET /v1/auth/session`, and `POST /v1/auth/logout`. This replaces Clerk token verification. Set `GROUPIFY_DEV_AUTH_ENABLED=true`, `NODE_ENV=development` or `test`, `MONGODB_URI`, and `MONGODB_DATABASE`. The fixed test OTP is `222222`. When authentication is enabled, readiness also checks MongoDB. Production use fails closed.

Registration creates an unverified Mongo `accounts` document with a unique case-normalized username, display name, salted scrypt password hash, and five-minute pending challenge. Login verifies the password and creates a new challenge. Verification consumes that challenge atomically, marks the account verified, and creates a session in Mongo `sessions`. The returned random bearer token is stored only as a SHA-256 hash server-side. Sessions expire in seven days, and logout revokes the current session. Protected HTTP and WebSocket paths check the current session and account state for each operation.

The verified identity maps to PostgreSQL `external_identities` using provider `groupify`, issuer `mongodb-local`, and the Mongo account ID as subject. PostgreSQL/PostGIS retains the app account and all ride/location data. Existing Clerk mappings are separate and are not migrated automatically.

Use only on a trusted HTTPS development backend. The fixed OTP does not prove phone or email ownership. Before a production rollout, implement per-challenge OTP generation and delivery, recovery, abuse limits, credential rotation, and a migration path for earlier accounts.
