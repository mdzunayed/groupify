# ADR-077 — Recorded ride distance

**Status:** In review. The owner chose this feature, and the database change it needs, on 2026-12-16 ("Record ride
distance"). No outside service is involved.

**Decision.** Profile (design 13) shows "1,260 km", and until now it showed "—" because distance was only counted on the
live screen and never kept. When a ride ends, the server now measures how far each rider went from the location points
they shared on it, and keeps that number with the ride. The points themselves are still deleted after 30 days.

**How it is measured.** The rider's points are taken in the order they were captured, and the live screen's "Covered"
rule is applied: a move counts only when it is larger than the two readings' combined uncertainty, so standing still
adds nothing from GPS jitter. Points less certain than 100 m are skipped, and so are jumps faster than 300 km/h, which
are bad readings. Distances are great-circle lines between the counted points, so a winding road reads a little short.
If a rider stops sharing and starts again later, the straight line between the two sessions is counted when it passes
these rules. A rider who shared no usable point has no distance (null), never 0 km.

**Database.** `ride_participants.distance_m` is a nullable whole number of metres (0 to 100,000 km). It is written once,
in the transaction that ends the ride, and copied with the rest of the row when an erased account's history moves to its
tombstone. Rolling the migration back is refused while any distance is recorded, because the points it came from may
already be gone.

**Server.**

- Ride history entries gain `distanceMeters`, the caller's own distance for that ride.
- `GET …/rides/history/stats` gains `measuredRides` and `totalDistanceMeters`, the caller's rides with a distance and
  their total. Riders only ever see their own distance.
- Rides that end because their community is archived during an account erasure keep no distance.

**App.**

- Profile's km tile adds up the recorded distance across the rider's communities ("1,260", or "4.2" under 10 km). With
  none recorded it stays "—". The caption says which rides it covers, such as "Distance counts the 39 of 42 rides where
  you shared your location."
- Past ride cards read "Dec 15 · 1h 20m · 42 km", and the community's past rides add the distance too.

**Not included.** Distance along roads (snapping to the map), other riders' distances, leaderboards, and measuring rides
that ended before this change.

**Checks.** Unit checks cover the measuring rules (clean moves, jitter, uncertain points, impossible jumps, a single
point and none). A database check shares points on a ride, ends it, and reads the distance and totals for a rider who
shared and one who did not, then checks that ending again changes nothing, that the distance outlives the points, and
that the rollback is refused. App tests cover the totals, the "—" case, the caption and the past ride cards.
