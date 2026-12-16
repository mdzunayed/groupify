# ADR-076 — "Going" on planned rides

**Status:** In review. The owner chose this feature, and the database change it needs, on 2026-12-16 ("'Going' on
planned rides"). No outside service is involved.

**Decision.** The designs count riders on rides that have not started: "18 joined" on Home (04) and Upcoming Rides (07),
and "Going · 18 participants" with "Participants (18)" on Ride Details (09). Until now a planned ride could not be
joined, so the app showed no count for it. A member can now say they are going to a planned ride. It tells the leader
who is coming. It is not joining: it grants nothing, shares no location and opens no chat, and riders still join the
ride once it starts.

**Database.** A new `ride_going` table holds one row per ride and member who said they are going, with the time they
answered. Its rows go with the ride (`ON DELETE CASCADE`), are removed when the ride starts, and are removed when the
account is erased. Rolling the migration back is refused while any rider is marked as going.

**Server.**

- `PUT` and `DELETE /v1/communities/{communityId}/rides/{rideId}/going` mark and clear the caller's answer. Both are
  idempotent, take an empty JSON body, need current community membership (any role) and answer 409 once the ride has
  started. The answer carries the ride's new count, from the same transaction. The ride row is locked for share, so an
  answer never lands on a ride that is starting.
- Every ride summary gains `going`, the caller's own answer. A planned ride's `participantCount` now counts the members
  going to it, under the active-ride rule: still a member, with an active account.
- The ride participant list (ADR-073) lists a planned ride's going riders, by role and then by when they answered.

**App.**

- Ride Details shows "I'm going" for a planned ride, or "Can't make it" once the rider is going. A Leader or
  Co-leader sees it beside "Start Ride". The status line reads "Going · 2 participants" (or "Planned · …"), and the
  Participants tab lists who is going.
- Ride cards on Rides read "18 going · Mountain Riders", with the green tick when the rider is one of them. Home's
  Upcoming Ride reads "You and 17 others going". My Rides lists the planned rides the rider is going to as well as the
  live rides they joined.
- With nobody going, the cards still name the community rather than show "0 going".

**Not included.** Reminders or notifications before a ride, a limit on riders, and turning "going" into joining
automatically when the ride starts.

**Checks.** Database and HTTP checks cover marking and clearing twice, the count and the list (by role and answer time),
deactivated accounts, bad input and other communities, the rollback refusal, clearing on start, the 409 afterwards, and
removal on account erasure, with every answer checked against the OpenAPI document. App tests cover the wording, the
request, a member and a leader answering from Ride Details, and the Rides cards and My Rides.
