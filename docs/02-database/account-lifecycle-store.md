# Internal Phase 5 account lifecycle store

**Status: internal PostgreSQL foundation only.** Migration
`1796100000000_account_recovery_cycle.cjs` adds a deletion cycle UUID, a
database request timestamp and a deadline exactly 720 hours later. It accepts
legacy deactivated accounts without a cycle; they cannot be recovered by this
store. A complete cycle is constrained by PostgreSQL, and rollback refuses
populated cycles.

`AccountLifecycleStore` locks the account and exact identity mapping in the
same database transaction used by protected app operations. A first transition
sets `deactivated`; a repeat returns the original cycle/deadline rather than
extending it. Recovery accepts only that cycle strictly before the database
deadline. The intermediate `active` row retains its cycle until a later
finalization, so a failed MongoDB step can be retried without inventing a new
deadline. Finalization clears the cycle only for the matching active row.

The store is **not registered in a NestJS module and has no public route**.
The [internal Mongo proof methods](development-lifecycle-proof.md) now exist,
and an [internal coordinator](account-lifecycle-coordinator.md) now invokes them
in disposable fixtures, but no API exposes that sequence. The store does
not itself verify a password or OTP, update MongoDB, revoke sessions, purge
data, or start a deletion worker. In particular, calling `beginRecovery` while
the Mongo account remains active would allow an old bearer token to regain
product access. A future orchestrator must first establish that Mongo is
inactive, verify the approved fresh password/OTP proof, revoke old sessions
before reactivation, and handle both cross-store retry directions. Do not wire
this store to an endpoint in isolation.

The focused disposable PostGIS integration checks a fixed 720-hour cycle,
repeat deactivation, immediate denial of protected writes, database rejection
of a deadline extension, a matching recovery, and denial after the deadline.
It does not prove the Mongo proof or irreversible erasure. See the
[completion path](../05-development/phase5-completion.md) and the
[Bangladesh retention proposal](../00-product/bangladesh-retention-proposal.md)
for remaining work.
