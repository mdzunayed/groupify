# Internal Phase 5 lifecycle coordinator

**Status: internal retryable sequence, not a public account-deletion flow.**
`AccountLifecycleCoordinator` uses the password/OTP proof and PostgreSQL cycle
store in a defined order. On deactivation it verifies a purpose-bound challenge,
commits the PostgreSQL inactive state and original 720-hour cycle, then revokes
Mongo sessions and marks the Mongo account inactive. On recovery it verifies a
new challenge, checks the PostgreSQL deadline, revokes every old Mongo session
before Mongo activation, then clears the PostgreSQL cycle.

The Mongo deactivation step revokes sessions before its final active-state
update. If that update fails, the account remains active in Mongo and can
start a new password/OTP challenge; PostgreSQL still blocks product operations.
The next attempt reuses the original PostgreSQL cycle. A recovery failure
before Mongo activation leaves Mongo inactive; a new challenge can retry while
the original PostgreSQL deadline remains open. The disposable integration test
injects an error between the stores in both directions, then proves retry,
fixed-cycle preservation and old-session denial.

The sequence is **not a distributed transaction**. A fresh Mongo bearer session
on the existing account-bootstrap route now repairs the specific case where
Mongo recovery succeeded but PostgreSQL cycle cleanup did not. Bootstrap
first verifies Mongo, then confirms the PostgreSQL row is active and clears
only its stale cycle. It neither reactivates a deactivated PostgreSQL row nor
trusts a caller-supplied account ID. Concurrent bootstraps are serialized by
the account/identity row locks; a repeat is a no-op.

These cases still need a durable reconciliation record/worker before public use:

- A process crash after one store commits and before the other step begins.
- A recovery step that fails or expires at the exact deadline after PostgreSQL
  has moved to active but Mongo remains inactive.
- A response lost after Mongo recovery succeeds before the rider can establish
  a fresh login and complete bootstrap; the repair is deferred until that login.
- A standalone Mongo account that was never bootstrapped to PostgreSQL.

No route, app control, scheduled erasure, shared-record handling or deletion
claim is added. The fixed OTP stays development/test only. See the
[proof contract](development-lifecycle-proof.md), [SQL store](account-lifecycle-store.md)
and [Phase 5 completion path](../05-development/phase5-completion.md).
