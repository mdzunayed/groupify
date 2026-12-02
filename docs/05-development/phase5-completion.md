# Phase 5 status and acceptance evidence

Phase 5 remains **in progress**. The development identity system uses MongoDB
accounts, password hashes, revocable bearer sessions and fixed test OTP
`222222`. PostgreSQL/PostGIS holds app and ride data. Clerk is not in the
runtime. The fixed OTP and all destructive account routes are limited to
development/test configuration; they are unsuitable for production identity.

| Tracker task | Implemented on `task/p5-retention-policy-contract` | Remaining acceptance evidence |
| --- | --- | --- |
| T040 OTP | Purpose-bound registration, login, recovery, deactivation and deletion challenges; expiry and attempt limits | Physical device proof; real delivery is deferred by the owner until after the development phase |
| T041 Registration/login | MongoDB account creation and verified login, web and app flow | Native device proof; production identity configuration is deferred |
| T042 Sessions | Hashed expiring sessions, revocation on logout/deactivation/deletion and active-account checks | Native persistence and deployed lifecycle validation |
| T043 Rider profile | Active-self text and sanitized 512-pixel PNG photo GET/PUT/DELETE, stored under the SQL profile FK; app picker/display/remove | Physical Android camera roll and image round trip |
| T044 Deactivation/recovery | Fresh password/test-OTP proof, fixed 720-hour recovery cycle, crash reconciliation and maintenance loop | Deployment supervision, alerting and physical Android validation |
| T045 Deletion/retention | Separate deletion challenge, default-off HTTP/app request, scoped holds, due-account worker, SQL/Mongo redaction, local photo/queue removal, shared ride/chat/SOS retention command | Backup rotation and restore suppression drill, deployed operations, legal review, provider-copy inventory |
| T046 Auth security | Denied inactive access, bounded OTP attempts, stale-session rejection, concurrent hold/recovery/erasure integration fixtures | Physical device security proof; production OTP is deferred |

The owner approved the [category-specific product retention schedule](../00-product/bangladesh-retention-proposal.md)
for Bangladesh and asked to keep the test OTP temporarily. The schedule is a
product rule, not verified Bangladesh law. `202 Accepted` for a deletion request
means inactive with erasure pending; only the due job may report local erasure
complete. A legal hold or unresolved SOS blocks the due job and emits a
nonzero maintenance result. Shared completed rides have independent 90-day chat
and 12-month resolved SOS/ride cleanup; active scoped holds stop their affected
deletion.

## Local development operations

Set `NODE_ENV=development`, `GROUPIFY_DEV_AUTH_ENABLED=true`, the MongoDB and
PostGIS variables, and explicitly enable
`GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED=true` and
`GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED=true` for the deletion request flow. Run
`npm run build` from `backend/`, then run `npm run account:maintenance` under a
service supervisor. It repeats reconciliation, account erasure, detailed
location purge and shared-record retention every 60 seconds by default.
`GROUPIFY_ACCOUNT_MAINTENANCE_ONCE=true` runs one cycle. Its structured JSON
contains per-job counts; alert on `healthy:false`, blocked or failed erasure,
missing cycles, or stalled completion. The runner and HTTP route refuse
production configuration. Backups must not restore erased records into service.

## What is still required to mark Phase 5 complete

1. Select deployment and backup storage, implement encrypted backup rotation
   within 30 days, and prove restore suppression on an isolated restore before
   reopening access. Maintain the minimal erasure ledger outside the restored
   stores for the backup lifetime. Inventory logs and provider-held copies.
2. Have the Bangladesh policy reviewed against current applicable obligations;
   configure designated hold operators, review cadence and unresolved SOS
   handling. A hold currently delays the entire account erasure job, so
   category-specific partial erasure is still needed if a hold persists.
3. Deploy and supervise the maintenance process with alerts and a real schedule.
   Run recovery, erasure, hold/release and photo flows on a physical Android
   build. Accessing this chat on an Android phone does not give the cloud
   workspace access to its app runtime or test results.
The owner's decision to keep the test OTP does not block this development
milestone. It remains a separate production release requirement.

Disposable MongoDB/PostGIS integration and app checks verify code behavior,
not deployed backups, legal interpretation or physical Android behavior.
The latest disposable run passed 168 backend integration cases and a 27-migration
rollback/reapply cycle; 74 backend unit checks, app typecheck/lint, 11 app unit
checks, 88 navigation checks and Android JavaScript export also passed.
