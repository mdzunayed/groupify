# Internal Phase 5 account lifecycle store

**Status: internal PostgreSQL foundation only.** Migration
`1796100000000_account_recovery_cycle.cjs` adds a deletion cycle UUID, a
database request timestamp and a deadline exactly 720 hours later. Migration
`1796103600000_account_recovering_state.cjs` adds a blocked `recovering` state,
which requires an existing cycle. Migration
`1796107200000_account_deactivating_state.cjs` adds a blocked `deactivating`
state for a PostgreSQL-accepted deactivation awaiting MongoDB completion and
updates the consent/speaker triggers to release on that first blocked state.
The schema accepts
legacy deactivated accounts without a cycle; they cannot be recovered by this
store. A complete cycle is constrained by PostgreSQL, and rollback refuses
populated cycles.

`AccountLifecycleStore` locks the account and exact identity mapping in the
same database transaction used by protected app operations. A first transition
sets `deactivating`; after MongoDB disables the account, finalization sets
`deactivated`. A repeat returns the original cycle/deadline rather than
extending it. Recovery starts only from `deactivated` and accepts that cycle
strictly before the database deadline. The intermediate `recovering` row retains its cycle and remains
unauthorized for product operations while MongoDB is still inactive. A failed
MongoDB step can be retried without inventing a new deadline. Finalization
atomically sets `active` and clears the matching cycle after Mongo activation.
An internal settlement operation can lock an expired `recovering` row while
MongoDB atomically closes the same recovery challenge or confirms its recorded
completion. The SQL transaction then restores `deactivated` or finishes
`active`, respectively. A closed row retains its original deadline for later
retention processing. A bounded development reconciliation command now calls
this operation; a deployment schedule is not yet configured.

The store is **not registered in a NestJS module and has no public route**.
The [internal Mongo proof methods](development-lifecycle-proof.md) now exist,
and an [internal coordinator](account-lifecycle-coordinator.md) now invokes them
in disposable fixtures, but no API exposes that sequence. The store does
not itself verify a password or OTP, update MongoDB, revoke sessions, purge
data, or start a deletion worker. The coordinator must verify the approved
fresh password/OTP proof, revoke old sessions before Mongo reactivation, and
handle both cross-store retry directions. Do not wire this store to an endpoint
in isolation.

The focused disposable PostGIS integration checks a fixed 720-hour cycle,
repeat deactivation, immediate denial of protected writes, database rejection
of a deadline extension, a matching recovery, and denial after the deadline.
It does not prove the Mongo proof or irreversible erasure. See the
[completion path](../05-development/phase5-completion.md) and the
[Bangladesh retention proposal](../00-product/bangladesh-retention-proposal.md)
for remaining work.
