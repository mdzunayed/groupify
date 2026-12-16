# ADR-070 — Road routes saved with the route

**Status:** In review. The owner approved this database change on 2026-12-16 ("Save road routes and stop names on the
server": "Yes, save both"), after choosing Geoapify's free plan ([ADR-067](ADR-067-geoapify-map-tiles.md)) for maps,
search and routes. Stop names came first ([ADR-069](ADR-069-route-stop-names.md)).

**Decision.** While a Leader or Co-leader plans a route, the app asks Geoapify's
[Routing API](https://apidocs.geoapify.com/docs/routing/) for the road between each pair of consecutive stops (the
breakpoints in order, then the destination), and saves that road with the stops. Every rider then sees the same road on
the planning map, in Ride Details and on the live ride map, and the same road distances, without asking Geoapify again.

**Who asks Geoapify.** The leader's phone, with the app's own map key, as for tiles and place search. The server has no
Geoapify key and makes no outside request; it checks and stores what the phone sends. Each request covers one leg, which
costs one credit of the free plan's 3,000 a day, so a route with five stops costs four credits when it is planned. The
app waits for a 0.6 second pause in editing, asks for the legs it does not have one at a time, and keeps every leg it
found while the screen is open, so moving a stop back asks for nothing. Saving asks at once for any leg still missing.
Geoapify's terms allow results to be stored; the maps credit Geoapify and OpenStreetMap wherever the road is drawn.

**Which roads.** The ride type chooses Geoapify's `motorcycle` or `bicycle` profile; a ride without a type uses
`motorcycle`. Changing the type on Create Ride asks for the road again for the new type.

**Shape.** `road` is `{ mode, legs }` with one leg per pair of consecutive stops. A leg is `{ distanceMeters, points }`:
the road's length in whole metres (0 to 20,000,000) and its line as an encoded polyline with six decimal places,
latitude first, which must decode to at least two points inside WGS84. A whole road keeps to 5,000 points and 60,000
characters, well inside the API's 100 kB request limit; the app simplifies each line (Douglas–Peucker, from 2 m up to
1 km only as far as needed) to fit.

**All or nothing.** A road is saved only when every leg has one. When a leg cannot be found (no connection, no road, the
daily limit), the planner says so, joins those stops with straight lines, offers "Try again", and the route can still be
saved without a road. Distances are then straight lines, labelled as such, as before.

**Storage.** A new nullable `rides.route_road` JSONB column, beside `route_plan`. It is written only by route
replacement, together with the plan and in the same revision: a replacement with `road` saves it, a replacement without
it (including older clients) clears it, so a stored road always belongs to the stored stops. The API decodes every
polyline and checks its points, sizes and leg count. The database check `ride_route_road_valid(route_road, route_plan)`
keeps the stored shape, the mode, whole-metre distances, the polyline alphabet, the total size and the leg count in
step with the plan's stops. Neither checks that a leg's line starts and ends at its stops: like the stops themselves, the
road is the plan of a Leader or Co-leader, and the app sends only what Geoapify returned.

**API.** `PUT .../route` accepts an optional `road` (null or omitted saves none). Route reads and replacement results
always return `road`, null when there is none. Ride history and events are unchanged.

**App.** The planner draws found legs as solid lines that follow the road and the rest as dotted straight lines, and
shows each stop's distance from the one before "by road" when its leg has one. Opening a route saved without a road finds
one, and Save then stores it. Ride Details shows the road length ("128 km by road") and each stop's road distance, and
its route preview draws the road. The live map draws the road under the rider's trail. On the live ride the next stop
and the remaining distance are measured along the road ([ADR-071](ADR-071-live-road-distances.md)); turn-by-turn
directions and ETA stay out (owner decision D9).

**Retention.** The road is part of the ride's route and has its retention: it stays with the ride row like the stops.

**Migration.** `1796132400000_ride_route_road` adds the function, the column and the check. Rollback locks `rides` and
refuses while any ride has a saved road, then drops the check, the column and the function.

**Checks.** Unit checks cover polyline counting, saving, reading and clearing the road, and refusing malformed roads.
Database checks cover a saved road read back as saved and cleared by a save without one, every SQL rule, and refused and
successful rollback. HTTP checks cover the road in route responses against the OpenAPI document. App tests cover the
polyline codec against the server's encoder, simplification within the limits, reading Geoapify's answer and its
failures, the pause and the leg cache, a saved road reused as it was, saving, the planner's lines and distances,
failure and retry, Ride Details and the live map's fit.

**Open.** A check with the real key on a phone. Remaining distance along the road on the live ride followed in
[ADR-071](ADR-071-live-road-distances.md).

**Reversibility.** Dropping the feature means saving routes without `road` (which clears it) and rolling back the
migration. The stops never depend on the road.
