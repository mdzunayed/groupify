# ADR-071 — Live ride distances along the road

**Status:** In review. Builds on the road saved with the route ([ADR-070](ADR-070-road-routes.md)). It needs no outside
service, no new request and no database change.

**Decision.** On the live ride, when the route has a saved road, the app measures the next stop and the rest of the
route along that road, from the point on it closest to the rider's last position, instead of in straight lines. The phone
works this out from the road it already loaded with the route; nothing more is sent or asked for.

**Placing the rider.** The app finds the point of each segment of the road's line closest to the rider. A rider more
than 250 m from the road (off the route, or a poor reading) is not placed on it. Each stretch of the road that stays
within 30 m of the closest distance is one pass of the road near the rider, so a road that passes the rider more than
once (out and back on the same road, or a loop that crosses itself) gives several passes. The rider's direction, from
their latest shared point at least 50 m away, then keeps the passes that run within 60° of it. If the passes left are
more than 200 m apart along the road, the rider is not placed.

**Distances.** The saved line is simplified, so each leg's length along the line is scaled to the road distance Geoapify
gave for the leg. The next stop is the end of the rider's leg, and within 150 m of it the stop after it is shown, as with
straight lines. Remaining is the road from the rider's point to the last stop: the destination, or the last breakpoint
of a route without one.

**Labels.** With the road, the Navigation tab shows "Remaining" as in design 10, the sharing card says "Along the road"
and the caption "Distances along the planned road". When the route has no road or the rider is not placed on it,
distances are straight lines, as before, and say so: "To destination", "Straight line" and "Straight-line distances".
"About these numbers" explains both, with the 250 m limit.

**Not included.** ETA and turn-by-turn directions (owner decision D9). Distances to other riders stay straight lines,
and Covered still adds up the straight lines between the rider's own shared points.

**Checks.** App tests cover a rider on and beside the road, scaling to the saved distances, the 250 m limit, arriving at
a stop, the end of the route, a leg between two stops at the same place, a long stretch of short segments beside the
rider counted once, an out-and-back road with and without a direction, the direction from the trail, a route without a
road, and the live screen with the road and off it.

**Reversibility.** App only: removing it returns the live ride to straight-line distances.
