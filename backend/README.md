# Groupify backend foundation

This is the beginning of the approved NestJS modular monolith. It provides health/readiness, local PostGIS/Redis, migrations, development identity and internal account/community boundaries. Public product workflows, ride-specific permissions, production realtime and deployment remain unfinished.

An internal [account authorization transaction](../docs/02-database/account-authorization-foundation.md)
now maps verified external identity to active accounts under database row locks.
It backs explicit development bootstrap and active-self text; lifecycle endpoints are opt-in for development. The account/link migration
refuses a destructive downgrade when either table contains data.
An [internal recovery-cycle store](../docs/02-database/account-lifecycle-store.md)
now records a fixed PostgreSQL deadline and blocks account access after a
deactivation transition. [Development-only Mongo proof methods](../docs/02-database/development-lifecycle-proof.md)
now check password and purpose-bound OTP and handle inactive-account/session
state. An [internal coordinator](../docs/02-database/account-lifecycle-coordinator.md)
sequences them with bounded crash reconciliation. The default-off development
lifecycle API requires fresh password and purpose-bound test OTP proof.
The [erasure control foundation](../docs/02-database/account-erasure-controls.md)
records deletion intent, a fixed deadline, scoped legal holds and a due erasure
job. The default-off development deletion route reports pending erasure;
`account:maintenance` runs reconciliation and local erasure. Deployment backup
and restore suppression remains unproven; see the [Phase 5 status](../docs/05-development/phase5-completion.md).
After a verified Mongo login, account bootstrap also finalizes a blocked
PostgreSQL `recovering` row left by a completed Mongo recovery. It never
reactivates a `deactivated` row;
the [reconciliation limits](../docs/02-database/account-lifecycle-coordinator.md)
must be resolved before a public lifecycle route.
For development/test recovery cycles that expire in PostgreSQL's blocked
`recovering` state, `npm run account:reconcile-expired` performs one bounded
reconciliation pass after `npm run build`. It needs the same database/MongoDB
variables as the development backend. A scheduler is not configured; run it
again if its JSON result reports `selected: 100` or any failures. It does not
delete accounts or shared records.
`npm run account:reconcile-deactivation` similarly finishes up to 100
PostgreSQL-accepted `deactivating` cycles per run, including when the original
OTP challenge has expired. Both commands require development/test identity
mode and report only counts. `npm run account:maintenance` repeats both,
due erasure, detailed location purge and shared-record retention with
structured cycle results. Supervise it separately from the web server.
For manual development testing, set `GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED=true`
alongside the MongoDB auth variables. The password/test-OTP deactivation and
recovery endpoints in the [authentication guide](../docs/authentication-backend.md)
disable and restore access without deleting data. They remain off by default
and outside development/test.
Explicit internal provisioning can atomically create an account/link or resolve
the same existing active identity. Concurrent attempts converge without orphan
accounts; inactive mappings are never reactivated. The [development bootstrap API](../docs/03-api/development-account-bootstrap.md) invokes provisioning explicitly; authentication alone never creates an account.

An internal [community creation core](../docs/02-database/community-creation-core.md)
atomically creates a community and its verified active creator's Leader membership.
It has no public endpoint, invitation, role-editing or ride/location permission.

The internal [management authorization boundary](../docs/02-database/community-management-authorization.md)
enforces the approved current-community Leader/Co-leader grants under membership
row locks. Exact operation/resource rules and public mutators remain separate work.

The internal [ride draft core](../docs/02-database/ride-creation-core.md) reuses
current Leader/Co-leader ride management to commit immediate or future scheduled
drafts. The [internal lifecycle](../docs/02-database/ride-lifecycle-core.md) adds
explicit start/end under owner-confirmed community Leader/Co-leader authority.
The [scoped development HTTP commands](../docs/03-api/development-rides.md) expose
create/start/end under the existing identity gate. No app entry, participant or
tracking capability is added; remaining participation, role and complete lifecycle
policy stays open.

An [opt-in development WebSocket probe](../docs/03-api/development-websocket.md)
authenticates before upgrade and each supported account-check message on the
existing HTTP server. It is disabled by default and in production, and adds no
product broadcast, room, chat/PTT/SOS/location or automatic account creation.

The app's [ride events socket](../docs/03-api/websocket.md) at `/v1/events` sends subscribed ride participants hints that
chat, positions, SOS, the floor or the ride changed ([ADR-082](../docs/01-architecture/architecture-decisions/ADR-082-ride-signals-websocket.md)).
It is on in every environment; set `GROUPIFY_WS_ENABLED=false` to turn it off.

[Notifications](../docs/03-api/push-devices.md) for an SOS, a ride starting or a new chat message reach riders whose app is
closed through Firebase Cloud Messaging ([ADR-083](../docs/01-architecture/architecture-decisions/ADR-083-fcm-push-notifications.md)).
Set `GROUPIFY_FCM_PROJECT_ID` and `GROUPIFY_FCM_SERVICE_ACCOUNT_FILE` (the path of the Firebase service account's JSON key,
kept on the server and never committed). Without them phones can still register, and nothing is sent.

[Push-to-talk voice](../docs/03-api/ride-voice.md) goes over Agora
([ADR-084](../docs/01-architecture/architecture-decisions/ADR-084-agora-ptt-voice.md)): the server signs each rider's
token, and only the floor holder's session gets a 30-second right to publish audio. Set `GROUPIFY_AGORA_APP_ID` and
`GROUPIFY_AGORA_APP_CERTIFICATE` (a server secret, never committed or put in the app) and switch on co-host
authentication in the Agora project, or Agora will not enforce who may speak. Without them the endpoint answers 503 and
the app is floor control only.

Development authentication uses MongoDB account documents, password hashes, fixed test OTP challenges and revocable sessions. It is disabled in production. See [configuration and evidence](../docs/authentication-backend.md).

## Local development

Use the Node version in the repository's `.nvmrc` and Docker Compose. From `backend/`:

1. Run `npm ci`.
2. Supply a local `POSTGRES_PASSWORD` securely in your shell or environment settings, then run `docker compose up -d --wait`. Keep the same password while reusing the database volume; changing the variable does not rotate an existing database password.
3. Set `DATABASE_URL` to the local `groupify` database using the `groupify` user and the URL-encoded password. Set `REDIS_URL` to `redis://127.0.0.1:6379`. Set `MONGODB_URI` and `MONGODB_DATABASE`, `GROUPIFY_DEV_AUTH_ENABLED=true`, and `NODE_ENV=development` for local account login. The optional `POSTGRES_PORT`, `REDIS_PORT`, and `MONGO_PORT` variables change the published local ports.
4. Run `npm run migrate:up`, `npm run build`, and `npm start`. The server binds to `127.0.0.1:3000` by default; `HOST` and `PORT` can override this.

Instead of setting the variables in every shell, you can copy `.env.example` to `.env` (git-ignored, never commit it), fill it in,
and use `npm run migrate:local` and `npm run start:local`, which read it. Variables already set in the shell take precedence.
If PostgreSQL or MongoDB is already installed on the machine (common on Windows), it holds port 5432 or 27017 and Docker cannot
start that container: set `POSTGRES_PORT=5433` (or `MONGO_PORT`) for `docker compose up` and use the same port in the URL. Every
request then answers 503 until `GET /health/ready` returns `{"status":"ok"}`.

In a managed environment whose HTTPS proxy uses a private CA, set `GROUPIFY_CONTAINER_BUILD_CA` to the CA certificate path for `npm run test:container` or `npm run test:integration:docker`. The Docker build mounts it as a BuildKit secret for dependency installation; TLS verification stays enabled and the certificate is not copied into the image.

The checked-in Compose configuration is for local development. Its ports bind to loopback, and its Redis instance has no authentication. Production hosting, access controls, TLS and secret handling must be configured separately; they are not selected or proven by this setup.

## Health and testing

- `GET /health/live` returns `200` when the process serves requests.
- `GET /health/ready` returns `200` only when PostgreSQL with PostGIS and Redis respond, plus MongoDB when local authentication is enabled and every local migration is recorded as applied. Missing, invalid, unreachable, or unmigrated dependencies return `503` without connection details. The database role needs read access to `public.pgmigrations`, and deployments must include the `migrations/` directory. This check compares migration names; it does not verify migration contents or product behavior.
- `npm test` builds the backend and runs health and HTTP-error checks, including malformed/oversized JSON, safe error/log contents and server-generated correlation IDs.
- `npm run test:integration:docker` creates isolated temporary Compose services with a generated password, checks migration repeatability and full empty-chain rollback/reapply, and verifies readiness against healthy, unmigrated, and failing dependencies. It removes only the containers and volume created for that test. The runner marks its own fresh database with the test-only `GROUPIFY_TEST_DISPOSABLE_DATABASE=true`; direct `test:integration` callers must explicitly assure an empty disposable target with that marker before the full-chain case can run. Never use it to authorize a production/shared-data rollback. See [the migration-cycle proof](../docs/06-testing/migration-cycle.md).

## Migrations and authorization boundary

`node-pg-migrate` tracks ordered, transactional migrations in PostgreSQL. The baseline verifies that PostGIS is already installed; it creates no product tables and does not own or remove the extension. Its down migration removes only the baseline's migration record. Future schema changes require reviewed migrations, a rollback or forward-recovery plan, and appropriate backup/restore evidence before use on shared data. Never treat a local migration test as evidence of a production rollback.

The health endpoints expose no product data. Future API and WebSocket operations must validate identity and enforce account state, membership, role, active-ride status, and consent on the server; an unimplemented policy must not become an implicit grant. Production OTP delivery, detailed role assignment, schema and API contracts remain open.

`node-pg-migrate` currently declares a vulnerable `glob` dependency range. The lockfile overrides it to `glob` 14.0.4; the migration integration checks exercise the selected combination. Reassess this override and upstream compatibility when dependencies are updated. The backend production-dependency audit reported no vulnerabilities on 2026-11-11; that is a point-in-time result, not a security review.


## HTTP errors and request IDs

All HTTP errors now use `{statusCode, code, message, requestId}` with a matching
`X-Request-Id` response header and `Cache-Control: no-store`. Readiness failures
therefore have a changed body; healthy/liveness success payloads are unchanged.
Request IDs are generated by the server, never accepted from caller headers.
5xx error logs contain only allowlisted correlation/status/code fields, without
raw exceptions or request data. See [API conventions](../docs/03-api/api-conventions.md)
for status mappings, compatibility details and the unimplemented product contracts.


## OpenAPI contract checks

The checked-in [OpenAPI document](../docs/03-api/openapi.json) covers health,
development account bootstrap/self-profile text, the default-off community creation
preview and shared errors. `npm run test:contract` builds and validates it
against loopback HTTP responses; it is also included in `npm test` and existing
CI. Swagger Parser/Ajv are development-only dependencies; no Swagger endpoint or
production provider is added. Focused readiness success/failure checks stub the
readiness service result. `test:integration:docker` validates actual dependency
responses against the same document when its required services are available.


## Development identity boundary

`IdentityModule` exports MongoDB account registration, password login, fixed test OTP verification and revocable opaque sessions. The endpoints are disabled by default and unavailable in production. See [configuration and limits](../docs/authentication-backend.md) and `npm run test:identity`.

## Module composition

`AppModule` composes HTTP infrastructure, health, identity, accounts, profiles,
communities, internal ride drafts and the optional development realtime transport.
Health owns its controller/private readiness service; HTTP infrastructure owns
request IDs/global error formatting; identity explicitly exports its development
verifier without product permissions. See [module boundaries](../docs/01-architecture/backend-modules.md).
Health file locations and migration discovery remain unchanged.

## Process lifecycle checks

`npm run test:process` builds and spawns the actual entry point with isolated
non-production configuration. It checks public health, invalid/busy ports, SIGTERM
completion and an in-flight request draining before HTTP disposal. It is included
in `npm test`. Startup failures emit fixed `startup_failed` reasons; the lifecycle
hook emits `http_shutdown_complete` after Nest disposes HTTP. No production shutdown
deadline or persistent/media drain is claimed. See [scope and reproduction](../docs/06-testing/backend-process-lifecycle.md).


## Active-self profile

Protected development GET/POST/PATCH `/v1/me/profile` reads/creates/edits only the
current active caller's text attributes. A strong profile-identity/version ETag
prevents lost updates and cross-representation stale edits. Missing/stale conditions
are safe 428/412. GET/PUT/DELETE `/v1/me/profile/photo` reads, replaces or removes
that caller's sanitized PNG photo. The app integrates text and photo editing;
physical Android proof remains outstanding. See [the text contract](../docs/03-api/self-profile-text.md).

## Controlled community creation preview

POST `/v1/communities` accepts only a name and atomically creates a community and
its verified active caller's initial Leader membership. It requires separate exact
`GROUPIFY_DEV_COMMUNITY_CREATION_ENABLED=true` plus development/test mode and
configured development identity; default/unconfigured/production access stays 503.
Creator eligibility remains an open product decision, so exercise only with
controlled development accounts. There is no app entry, listing, invitation,
membership mutation or ride grant. Separate POSTs create separate communities:
do not retry uncertain writes blindly. See [contract and remaining policy](../docs/03-api/development-community-creation.md).

## Container artifact

The digest-pinned Node26.13.0 multi-stage Dockerfile compiles from the backend
lockfile and packages production dependencies/migrations as non-root. The context
allowlist excludes environment files and local outputs; no provider key is baked
in. Production mode keeps development APIs/transport unavailable. Startup does not
apply migrations automatically. This is a review artifact, with hosting and
deployment still unselected. `npm run test:container` builds its own UUID image
and tests the actual service with loopback publication, read-only root, dropped
capabilities, safe production failures and clean shutdown. See
[configuration, evidence and limits](../docs/05-development/backend-container.md).
The Docker integration runner also exercises the packaged image against its own
migrated PostGIS/Redis network after the64-case suite. A marked/ownership-checked
test-only mode requires actual readiness200; standalone mode requires503 without
stores. Fixture URLs are passed through environment settings with no provider
key, credential argument/logging or external service deployment.
