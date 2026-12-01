# Internal Phase 5 lifecycle coordinator

**Status: internal retryable sequence, not a public account-deletion flow.**
`AccountLifecycleCoordinator` uses the password/OTP proof and PostgreSQL cycle
store in a defined order. On deactivation it verifies a purpose-bound challenge,
commits the PostgreSQL blocked `deactivating` state and original 720-hour cycle,
then revokes Mongo sessions, marks the Mongo account inactive and finalizes
PostgreSQL to `deactivated`. On recovery it verifies a
new challenge, checks the PostgreSQL deadline, places that account in the
blocked `recovering` state, revokes every old Mongo session before Mongo
activation, then atomically activates PostgreSQL and clears its cycle.

The Mongo deactivation step revokes sessions before its final active-state
update. If that update fails, PostgreSQL remains blocked in `deactivating`.
The bounded `account:reconcile-deactivation` command can finish an already
accepted cycle even if the original challenge expires; it keeps the SQL row
locked through Mongo completion. A recovery failure
before Mongo activation leaves Mongo inactive; a new challenge can retry while
the original PostgreSQL deadline remains open. The disposable integration test
injects an error between the stores in both directions, then proves retry,
fixed-cycle preservation and old-session denial.

The sequence is **not a distributed transaction**. A fresh Mongo bearer session
on the existing account-bootstrap route now repairs the specific case where
Mongo recovery succeeded but PostgreSQL activation did not. Bootstrap
first verifies Mongo, then locks the matching PostgreSQL `recovering` row and
activates it while clearing the cycle. It also clears a stale cycle on an
already active row from earlier internal builds. It never reactivates a
`deactivated` PostgreSQL row or trusts a caller-supplied account ID. Concurrent bootstraps are serialized by
the account/identity row locks; a repeat is a no-op.

An internal expired-recovery settlement now locks the exact PostgreSQL cycle
after its fixed deadline and asks MongoDB to close that cycle. MongoDB consumes
the pending challenge with an atomic update. If recovery activation already
won, its cycle marker lets settlement finish the PostgreSQL activation instead.
If closure wins, PostgreSQL returns to `deactivated` with the original cycle and
deadline intact. Retrying a closed cycle is safe. No expired challenge can
create a new recovery window, and neither outcome erases account data. The
bounded `account:reconcile-expired` command discovers up to 100 expired
`recovering` rows per run, holds an advisory lock against another copy of the
job, and reports outcome counts. A scheduler or operator must invoke it; it is
limited to development/test Mongo identity mode.

These cases still need resolution before public use:

- An unfinished recovery can stay blocked in `recovering` until the rider
  retries with fresh proof or the fixed deadline passes.
- Both reconciliation commands need a deployment schedule, monitoring and
  failure retry policy before public lifecycle use.
- A response lost after Mongo recovery succeeds before the rider can establish
  a fresh login and complete bootstrap; the repair is deferred until that login.
- A standalone Mongo account that was never bootstrapped to PostgreSQL.

No route, app control, scheduled erasure, shared-record handling or deletion
claim is added. The fixed OTP stays development/test only. See the
[proof contract](development-lifecycle-proof.md), [SQL store](account-lifecycle-store.md)
and [Phase 5 completion path](../05-development/phase5-completion.md).
