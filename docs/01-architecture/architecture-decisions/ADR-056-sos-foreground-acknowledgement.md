# ADR-056 — Foreground SOS status acknowledgement

**Status:** In review. This records a rider app report, not human attention or push delivery.

The active SOS status response derives each caller's relation as `trigger`, send-time `recipient` or `other`. A currently joined foreground app acknowledges only records marked `recipient` after receiving the status response. `POST /v1/communities/{communityId}/rides/{rideId}/emergencies/receipts` accepts a bounded unique list of emergency IDs. The server rechecks active account, community membership, active ride participation and each recipient snapshot row. An invalid or untargeted ID rejects the whole batch. Exact retries preserve the first `foreground_acknowledged_at` timestamp. A rider who joins after activation may see unresolved status as `other` but cannot retroactively become an intended recipient.

The new timestamp lives on the existing recipient row. It is not a claim that a rider read, understood or acted on the SOS, that all intended recipients were reached, or that background/push delivery occurred. The client keeps the active status visible if acknowledgement fails and retries while the ride view is foregrounded. A migration refuses to discard nonnull acknowledgement evidence on rollback. Alert transport, activation, summary reporting and offline SOS submission remain subsequent work.
