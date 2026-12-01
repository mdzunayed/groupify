# Phase 5 completion path

Phase 5 is **not complete**. The current MongoDB account flow is a development
login using the fixed test code `222222`; it is not the tracker’s delivered phone
OTP or a production identity system. PostgreSQL/PostGIS still owns app and ride
data. The local web fix on `task/p5-windows-local-login` only makes the existing
development flow usable on one PC.

| Tracker task | Current evidence | Needed for Phase 5 |
| --- | --- | --- |
| T040 Phone OTP | Fixed development OTP, five-minute challenge and attempt limits | Delivered, account-bound OTP and recovery delivery policy; provider and device evidence |
| T041 Registration/login | MongoDB username/password, OTP verification and browser flow | Production identity/migration plan and native validation |
| T042 Sessions | Hashed, expiring bearer sessions, explicit logout and active-account checks | Lifecycle-wide revocation and recovery checks, native persistence and device evidence |
| T043 Rider profile | Own text profile and browser editor | Picture storage/access/erasure, complete profile policy and native validation |
| T044 Deactivation/recovery | Internal PostgreSQL cycle store with blocked `deactivating`/`recovering` states, Mongo password/OTP proof, retryable coordinator, verified-login finalization and bounded reconciliation commands for both partial transitions; no public lifecycle flow | Deployment schedule/monitoring, UI and concurrent boundary tests |
| T045 Deletion/retention | No erasure worker | Approved category rules, cross-store erasure, shared-record treatment, legal holds and backup/restore proof |
| T046 Auth security | Rate limits, safe errors and existing integration checks | Full lifecycle abuse/race checks, production OTP and device security evidence |

The owner approved **password plus a fresh OTP challenge** as the development
proof for deactivation and recovery, using `222222` for now, and a strict 30-day
recovery window. This permits a development lifecycle implementation after a
cross-store transition and retry contract is specified. It does not approve
using the fixed OTP in production or treating an existing session as fresh proof.

The owner chose **category-specific retention rules**. Before irreversible
erasure, record an explicit rule for each category: Mongo credentials/sessions,
profile text and media, detailed location and device queues, community
membership/leadership, shared ride and route history, chat, SOS/emergency
evidence, operational logs, provider copies and backups. Each rule needs its
retention start and end, redaction or deletion action, legal exceptions and
restore behavior. Shared records have foreign-key dependencies and may contain
other riders' data; deleting the Mongo account alone cannot be called permanent
deletion.

The owner identified **Bangladesh** as the applicable jurisdiction. A
[category-specific proposal](../00-product/bangladesh-retention-proposal.md) is
ready for product and legal review; it is not enabled or accepted as law.

## Execution order

1. Verify the current development login and access-denial behavior, including
   OTP lockout and inactive-account rejection, against disposable stores.
2. Specify and implement development-only deactivation/recovery with fresh
   password/OTP proof, a single server-timed deletion cycle and session
   revocation. Make retries and Mongo/PostgreSQL partial failures safe. Do not
   expose a deletion-success claim until the erasure path exists.
3. Approve the category rules and implement/verify erasure, legal exceptions and
   restore suppression. Test the 30-day boundary and concurrent work.
4. Complete profile media, delivered OTP/production identity and physical
   Android validation. Reconcile the tracker only after evidence and owner
   acceptance.

The current [lifecycle contract draft](../02-database/account-profile-contract.md)
contains proposed SQL states and transition semantics, but predates the MongoDB
account change. It is a design input, not an implemented API or retention policy.
