# Bangladesh account-deletion retention policy

**Status: owner-approved product schedule on 2026-12-01; legal validation and
production enforcement remain pending.** The owner identified Bangladesh and
approved category-specific rules while retaining the development OTP `222222`.
Official Bangladesh legal sources could not be reached from this environment
(proxy CONNECT 403 on 2026-12-01), so these periods are product choices, not
claimed statutory requirements. Check current law and any actual legal hold
before production erasure is enabled.

The approved product baseline is immediate deactivation, 30 days to recover,
then deletion of personal data subject to valid legal retention. Deactivation
must revoke sessions and stop product/location access. A new password plus fresh
OTP challenge is required for a development deletion request or recovery; the
fixed code `222222` remains development-only. `30 days` below means 720 hours
from a server database timestamp; recovery must finish strictly before that
deadline. A request retry cannot restart the clock.

| Category | Approved product rule after an account-deletion request | Clock / completion evidence |
| --- | --- | --- |
| MongoDB account, password hash, OTP state and sessions | Revoke every session immediately. Retain only what is necessary for explicit recovery, then remove account credentials and challenges at the recovery deadline. | Original request timestamp + 720 hours; confirm Mongo deletion and session invalidation. |
| Own text profile, vehicle details and future photo/variants | Hide immediately. Erase owned text and every media copy at the recovery deadline. | Same deadline; require storage-provider deletion receipts, not just local row removal. |
| Detailed GPS samples and unsent device queue | Stop collection/sharing immediately. Erase samples at the earlier of 30 days after capture or the account-erasure deadline. Clear that account's queued samples when deactivated. | Capture time for each sample; queue deletion and database purge evidence. Recovery does not reset this clock. |
| Community membership and leadership | Revoke membership privileges immediately. At erasure, remove the membership and use a reviewed succession rule; if no eligible successor exists, archive the community for existing members. Keep no profile/name link to an erased creator. | Erasure deadline; verify grants are gone and no community has an unauthorized acting Leader. |
| Shared ride, route and completion history | Keep shared, non-location route/history for other participants for **12 months after ride completion**, then remove it. At account erasure, remove the departing rider's public identity and direct account link, retaining only an unlinkable internal tombstone where foreign keys require it. | Ride completion timestamp; scheduled purge and link-removal evidence. Open rides need an explicit close/archive rule. |
| Ride chat and receipts | At account erasure, replace that rider's message body and sender label with a deletion marker; remove their delivery/read receipts. Purge the entire shared chat **90 days after ride completion**. | Account-erasure deadline and ride-completion timestamp. |
| SOS/emergency events | Keep the fact, status and resolution of a shared event for **12 months after resolution** for participants' safety history; erase detailed location on its separate 30-day clock and remove the departing rider's identity at account erasure. An actual legal hold can extend the specific affected record only. | Resolution timestamp; separate hold authorization, expiry and release evidence. Unresolved events need a clock rule before deletion. |
| Application/security logs, backup copies and erasure ledger | Avoid raw tokens/passwords in logs; purge identifiable ordinary logs after **30 days**. Rotate encrypted backups within **30 days** and replay a minimal deletion ledger before any restored data becomes accessible. Keep ledger identifiers only as long as this replay need exists, then remove them. | Event/backup creation timestamps; restore drill proving erased accounts cannot reappear. An approved legal hold must name its category and end condition. |

The bold periods are **product limits**, not Bangladesh statutory periods.
Implementation defaults for shared-record cases are:

- **Leadership:** promote the longest-serving active Co-leader; otherwise the
  longest-serving active Member. Ties use the immutable account ID. If no
  eligible member remains, archive the community and deny new rides or grants.
- **Open rides:** remove the departing rider's current participation and
  pending work. Rides with another eligible Leader/Co-leader continue. A ride
  without one is closed as a system action before the community is archived.
  Draft rides without an eligible manager are archived, not surfaced as open.
- **Unresolved SOS:** keep the location-free event until resolution. An
  unresolved event requires a reviewed incident hold and must be revisited at
  least every 30 days; no indefinite implicit hold. The 12-month clock starts
  when it is resolved. Detailed GPS still follows its separate 30-day clock.
- **Legal holds:** only a designated operator may create a scoped hold with a
  case reference, category, reason, start, review date and expiry. A hold never
  restores access or suspends location-sample minimization unless its recorded
  authority specifically requires it. Expired holds stop blocking erasure;
  renewal is an audited new decision.
- **Chat:** other participants may see a deletion marker in place of the
  departing rider's message body and label. Receipt rows belonging to that
  rider are removed.

These defaults are implementation choices following the owner's category
approval. They require validation against the deployed product and applicable
law before permanent deletion is switched on. They do not authorize a worker
to delete shared data while an unresolved legal hold exists.

Implementation must record each step's success or retryable failure. A 202
response to deactivation means the account is inactive and erasure is pending;
it must never mean personal data has already been deleted. Confirmed erasure
requires evidence across MongoDB, PostgreSQL/PostGIS, device queues, media
storage and backups, with a restore test.
