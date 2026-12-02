# Account erasure controls

The owner-approved [product schedule](../00-product/bangladesh-retention-proposal.md)
sets a fixed 720-hour recovery window after a deletion request. The request
requires a separate password plus purpose-bound test OTP challenge in
development/test and returns `202` with erasure pending. Recovery removes the
matching erasure job; a retry cannot extend the deadline.

`account_erasure_jobs` stores the exact cycle, request time, deadline, status,
attempts, reason code, and completion/tombstone reference. A legal hold has a
category, case, operator, review and expiry, and its trigger locks the account
row to serialize with erasure. The due worker locks the account and job,
checks the original deadline, active holds and unresolved SOS, deletes the
inactive Mongo credentials/sessions, then redacts SQL identity references and
owned profile/photo/location data. It promotes an eligible community successor
or archives the community and closes its active rides. Failed attempts remain
retryable; completion only follows the SQL commit. The worker is development
only and runs through `npm run account:maintenance` or `npm run account:erase-due`.

The separate `account:purge-shared` command removes expired chat at 90 days
after completion, resolved SOS at 12 months after resolution, and completed
ride history at 12 months after completion. Scoped active holds and unresolved
events stop affected deletion. Detailed location has its own capture clock.

Local completion is not proof of backup or provider-copy erasure. No deployed
backup store, external erasure ledger or restore gate is configured. A hold
currently blocks the entire due-account job; category-specific partial
erasure is pending. See [Phase 5 status](../05-development/phase5-completion.md).
