# ADR-069 — Stop names on the saved route

**Status:** In review. The owner approved this database change on 2026-12-16 ("Save road routes and stop names on the
server": "Yes, save both"). Road routes follow in a separate change ([ADR-070](ADR-070-road-routes.md)).

**Decision.** A destination or breakpoint may carry an optional place name, such as "Riverside Cafe". The name lives
inside the existing `rides.route_plan` JSON, next to the stop's latitude and longitude, so it is saved, revised and kept
exactly like the coordinates ([ADR-027](ADR-027-ride-route-representation.md)): whole-plan replacement with the expected
revision, draft rides only, readable by current members.

**The rule.** The API applies the ride title rule ([ADR-061](ADR-061-ride-title-and-type.md)): Unicode NFC, surrounding
whitespace trimmed, 1 to 80 code points, no control characters or lone surrogates. `null` or no `name` means the stop has
none, and an unnamed stop is stored without a `name` key, so routes saved before this change are unchanged. The database
check (`ride_route_point_valid`) enforces the same rule, including NFC and the characters JavaScript trims, so every
stored name reads back through the API unchanged.

**API.** `PUT .../route` accepts `name` on each point (`RidePoint`). Route reads and replacement results return every stop
with `name`, null when it has none (`RideStop`), and ride history returns the destination's name the same way.

**App.** Picking a place from search names the stop with the place's name, cut to 80 code points at a whole character
when longer. Tapping a stop in the planner names, renames or clears it, and coordinate entry takes an optional name. The
app writes ড়, ঢ় and য় as NFC does (letter and nukta), so its 80-character check counts what the server counts. Names
show in the planner's stop list, on Create Ride, in Ride Details ("1. Riverside Cafe", "To Lakeview Point"), under the
ride title on the live ride ("To Lakeview Point", as in design 10) and in the next-stop line.

**Retention.** A name is part of the route plan and has its retention: it stays with the ride row like the coordinates.

**Migration.** `1796128800000_ride_route_stop_names` replaces the point check function. Rollback locks `rides` and refuses
while any stop has a name, then restores the strict check.

**Checks.** Unit checks cover normalization, storing names only when present, and refusing empty, blank, too long,
non-text and control-character names. Database checks cover a named round trip, every rule at the SQL level, names the
database accepts reading back unchanged, and refused and successful rollback. HTTP checks cover names in route responses
and history against the OpenAPI document. App tests cover the model, saving, naming and renaming, place picks, Ride
Details and the live ride.
