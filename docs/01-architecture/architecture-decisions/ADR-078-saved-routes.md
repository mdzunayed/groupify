# ADR-078 — Saved routes

**Status:** In review. Saved Routes was the last item on the owner's feature list, and its database change was offered
with the others on 2026-12-16; the owner asked for it next ("Next"). No outside service is involved.

**Decision.** Profile (design 13) lists "Saved Routes", which until now said "Coming soon" (D8). A rider can now keep a
route they liked, its stops and the road between them, and plan a later ride on it. A saved route is the rider's own: it
belongs to their account, not to a community, and nobody else can read it. Riders in Bangladesh often repeat the same
weekend loops, so planning one again should not mean placing every stop again.

**Database.** A new `saved_routes` table holds the account, a name, the stops (`route_plan`) and the optional road route
(`route_road`), and when it was saved. It reuses the ride route checks (`ride_route_plan_valid`,
`ride_route_road_valid`), so every saved route is one a ride can take, and a saved route needs at least one stop. The
name follows the stop name rule (ADR-069), checked by the same function. A rider keeps at most 50; two saves at once take
turns, so the limit holds. An erased account's saved routes are deleted with it. Rolling the migration back is refused
while any route is saved.

**Server.**

- `GET /v1/me/routes` lists the caller's saved routes, newest first.
- `POST /v1/me/routes` saves `{name, destination, breakpoints, road?}` with the ride route's checks and answers 201; a
  51st route is refused with 409.
- `DELETE /v1/me/routes/{routeId}` deletes one; a route that is not the caller's reads as absent (404).

**App.**

- Ride Details' Route tab has "Save route" for any rider who can see a route. It asks for a name, filled in with the
  ride's title, and says where to find the route.
- Profile › Saved Routes lists them with each route drawn, "2 stops · 18 km by road" (or the straight-line distance
  between stops when the route has no road), the destination and the day it was saved, and lets the rider delete one.
- Planning a ride (Create Ride and Edit Route) offers "Use a saved route". It fills in the stops and their road, after
  asking before it replaces stops already added. A road saved for motorcycle roads is found again for a bicycle ride.

**Not included.** Sharing saved routes with a community, renaming or editing a saved route (save it again instead), and
routes from rides planned by others being saved automatically.

**Checks.** HTTP checks cover the documented shapes, refused queries, bodies and non-JSON writes, and that bad input
fails before any database work. Database checks cover saving, listing, deleting, privacy between riders, the limit under
racing saves, the table checks, erasure and the refused rollback. App tests cover saving from Ride Details, the limit
message, the list and deleting, the empty list, and planning on a saved route with its road.
