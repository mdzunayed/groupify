# Internal development account lifecycle proof

**Status: internal MongoDB proof and cross-store fixture only.** The owner chose
password plus a fresh OTP challenge for development deactivation/recovery, with
fixed code `222222` for now. Production OTP delivery and irreversible erasure
remain separate work. No lifecycle route or app control calls these methods.

The Mongo account now supports purpose-bound `deactivate` and `recover`
challenges. A deactivation challenge requires a current bearer session and the
account password, and binds its random ID to that exact session. Recovery
requires the inactive account's username and password, then binds its challenge
to the existing deletion cycle. Each challenge expires after five minutes and
stops accepting OTP after five wrong codes. The normal login OTP endpoint
rejects both lifecycle purposes, so a lifecycle challenge cannot issue a
session. Existing source and username rate limits also apply.

The disposable integration fixture exercises the intended order:

1. Verify the deactivation challenge and use its exact Mongo identity to lock
   the mapped PostgreSQL account. Commit one fixed 720-hour deletion cycle.
2. Copy that cycle to the Mongo account, mark it inactive and revoke all Mongo
   sessions. Product operations are already blocked by the PostgreSQL state;
   session and product reads fail after the Mongo transition.
3. Verify a fresh recovery challenge while Mongo is inactive. Begin recovery
   in PostgreSQL only while its database clock is strictly before the deadline.
   The old bearer still fails because Mongo remains inactive.
4. Revoke every old Mongo session before setting the Mongo account active, then
   clear the matching PostgreSQL cycle. A new password/OTP login succeeds; the
   old bearer stays invalid.

Mongo account IDs and PostgreSQL account IDs are different. The PostgreSQL
identity mapping binds them; a coordinator must pass the verified Mongo
identity to the SQL store and only then pass that store's cycle back to Mongo.
The [internal coordinator](account-lifecycle-coordinator.md) now sequences these
methods and proves retry for an injected failure between stores. It is not a
distributed transaction. Before a public route, add durable reconciliation for
a process crash or failure after either
store commits, a recovery response lost after Mongo activation, and challenge
expiry during a cross-store step. Do not claim confirmed
deletion: no media, shared-record, backup or legal-hold erasure runs here.

See the [internal SQL cycle store](account-lifecycle-store.md), the
[Phase 5 completion path](../05-development/phase5-completion.md), and the
[retention proposal](../00-product/bangladesh-retention-proposal.md).
