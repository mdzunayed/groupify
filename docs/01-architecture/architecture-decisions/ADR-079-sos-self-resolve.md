# ADR-079 — "I'm safe": the sender resolves their own SOS

**Status:** In review. The owner approved the direction on 2026-12-15 (decision D7 in the
[design implementation plan](../../05-development/design-implementation-plan.md#1-decisions-needed-before-the-affected-pages)):
the triggering rider's "I'm safe" self-cancel is the target behaviour, and it needs a backend rule and an ADR. No
database change and no outside service are involved.

**Decision.** Design 12 (SOS Activated) has a "Cancel SOS" button. Until now only a Leader or Co-leader could resolve an
SOS, so the screen offered "Close" and the SOS stayed active even when the rider who sent it was fine. The rider who
sent an SOS may now resolve it themselves.

**Server.**

- `POST /v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/resolve` accepts the SOS's sender as well
  as a current Leader or Co-leader. The sender must still be a current member of the community, as every caller must.
- It is the same resolution as a manager's: `resolvedBy` and `resolvedAt` are set once, a repeat returns the first
  receipt, and the history keeps the record. `resolvedBy` equal to `triggeredBy` is how anyone reading the record tells
  that the sender resolved it. No column is added.
- Any other Member is refused with 403 whether or not the SOS exists, so a Member cannot probe for SOS ids. Previously
  a Member was refused before the lookup; the answer to them is unchanged.
- As with a manager's resolution, the ride may already have ended.

**App.**

- While the rider's own SOS is active, SOS Activated shows "I'm safe · Cancel SOS". It asks first ("Mark yourself
  safe?"), then resolves. Once resolved, the screen reads "You marked yourself safe. Riders on this ride no longer see
  your SOS as active."
- The SOS is not resolved by closing the screen, by leaving the ride, or by stopping a queued SOS that has not reached
  the server; those keep their existing behaviour.
- Copy that said only a Leader or Co-leader can resolve an SOS now names the rider's own "I'm safe" as well.

**Not included.** Resolving another rider's SOS as a Member, undoing a resolution, and telling riders by notification
that an SOS was resolved (the active list and banner already drop it on the next check).

**Checks.** Integration checks cover the sender resolving over HTTP (with `resolvedBy` equal to `triggeredBy`), repeats
by the sender and by a Co-leader returning the same receipt, the SOS leaving the active list, the sender resolving after
the ride ends, and a Member refused with 403 for another rider's SOS and for an unknown id. Every answer is checked
against the OpenAPI document. An app test covers the confirmation, keeping the SOS active on "Keep SOS active", the
single resolve request and the resolved wording.
