# Push devices table

**In review** ([ADR-083](../01-architecture/architecture-decisions/ADR-083-fcm-push-notifications.md)); migration
`1796154000000_push_devices.cjs`, approved by the owner on 2026-12-24 with the choice of Firebase Cloud Messaging.

| Column | Type | Rule |
| --- | --- | --- |
| `token` | text, primary key | the phone's FCM registration token, 1–4096 characters of `A–Z a–z 0–9 : _ . -` |
| `account_id` | uuid | `accounts(id)`, `ON DELETE CASCADE`; indexed |
| `platform` | text | `android` or `ios` |
| `created_at` | timestamptz | when this account registered the token |
| `last_seen_at` | timestamptz | the latest registration; never before `created_at` |

- One row per token: registering a token another account holds moves it to the caller.
- An account keeps at most ten rows; registering another removes those seen longest ago.
- Rows are removed by the app on sign out, by deactivation (`account-lifecycle-store.ts`) and erasure
  (`erase-due-accounts.ts`), by the cascade when an account row is deleted, and when Firebase answers that a token is
  unregistered.
- The table holds no message, location or name. A token only lets Firebase reach a phone.
- Rollback refuses a table with rows, like the other tables; the app registers phones again after a reapply.
