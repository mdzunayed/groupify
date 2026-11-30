# ADR-054 — Last-known location in active SOS status

**Status:** In review. This is a foreground status read, not an alert delivery receipt or live GPS capture.

The active SOS status endpoint may include the triggering rider's sample already linked at activation. The read rechecks that the sample is from the same ride and rider, current location consent remains unrevoked, the rider still has active participation and community membership and an active account, and the sample follows the current consent grant and join. It also rechecks the existing 30-day capture and receipt window. The read holds share locks on the linked sample, consent, participant, membership, account and emergency through the transaction so a concurrent revocation or purge cannot return an uncommitted mixed view. A missing, revoked, purged or expired sample produces `location: null`; emergency status remains visible.

The rider view labels a point **last-known**, shows coordinates, accuracy and its capture time, and says it is not live. A null point is explicitly **Location unavailable**. No new precise-location copy is added to the emergency ledger. The 30-day purge still removes the original sample and nulls the link. On-device SOS capture, real-time position, alert delivery, emergency-history retention and legal exceptions remain separate work.
