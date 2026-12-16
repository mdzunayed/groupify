# Internal ride destination and breakpoints

The internal route representation follows
[ADR-027](../01-architecture/architecture-decisions/ADR-027-ride-route-representation.md)
and PR-07. This increment is in review.

`RidesModule` exports `RideRouteService`. Reads use current active account and
community membership; replacements require current Leader or Co-leader
`manage_rides` authority. See [ADR-028](../01-architecture/architecture-decisions/ADR-028-community-ride-workflows.md).

- `get(authorization, communityId, rideId)` returns the current committed plan.
- `replace(authorization, communityId, rideId, input)` replaces the full draft
  plan when its expected revision matches the locked row.

Replacement accepts exactly these fields; `road` is optional.

```ts
{
  expectedRevision: 0,
  destination: { latitude: 23.8, longitude: 90.4, name: "Lakeview Point" },
  breakpoints: [
    { latitude: 23.7, longitude: 90.3, name: "Riverside Cafe" },
    { latitude: 23.75, longitude: 90.35 }
  ],
  road: {
    mode: "motorcycle",
    legs: [
      { distanceMeters: 7420, points: "<encoded polyline>" },
      { distanceMeters: 9810, points: "<encoded polyline>" }
    ]
  }
}
```

Destination may be null. Breakpoints must be a dense array. Points contain
finite numeric latitude and longitude within WGS84 bounds and an optional
`name` ([ADR-069](../01-architecture/architecture-decisions/ADR-069-route-stop-names.md)).
A name follows the ride title rule: Unicode NFC, trimmed, 1 to 80 code points
and no control characters. `null` or no `name` means none, and an unnamed point
is stored without a `name` key. Repeated points and their order are preserved. A plan may contain breakpoints while its
destination is null. Set destination to null and breakpoints to an empty array
to clear the plan. The service copies input before yielding to authorization
and returns deeply frozen output.

The road route ([ADR-070](../01-architecture/architecture-decisions/ADR-070-road-routes.md))
is the road between consecutive stops (the breakpoints in order, then the
destination), which the leader's phone gets from Geoapify. `mode` is
`motorcycle` or `bicycle`. There is one leg per pair of consecutive stops, so a
road needs at least two stops. Each leg has its length in whole metres (0 to
20,000,000) and its line as an encoded polyline with six decimal places,
latitude first, decoding to at least two points inside WGS84. A whole road
keeps to 5,000 points and 60,000 characters. `null` or no `road` saves the plan
without one, which clears any saved road, so a stored road always belongs to
the stored stops.

The result contains `id`, `communityId`, `revision`, `destination`,
`breakpoints` and `road` (null when there is none). The service returns a point's `name` only when it has one; HTTP
responses always include `name`, null when the stop has none. IDs come from the scoped database row. Existing rides start at
revision zero with an empty plan. Each replacement increments the revision,
including a clear or an identical replacement. Stale revisions and exhausted
integer revisions return 409. Read and reconcile after an uncertain commit
outcome. A blind retry with the old revision cannot overwrite newer intent.

Replacement locks the same ride row used by start/end and permits draft state
only. Active and completed plans remain readable by current community members.
Invalid input returns 400. A missing or differently scoped ride returns 404
after community authorization. Account and membership failures retain the
existing authorization status. The shared transaction returns a successful
result after commit and rolls back plan and revision together on failure.

`route_plan` JSONB and `route_revision` live on `rides`. SQL validates exact
point/plan fields, JSON types and coordinate bounds. Since
`1796128800000_ride_route_stop_names`, it also validates names with the API's
rule (including NFC and the whitespace JavaScript trims), so stored names read
back unchanged; rolling that migration back is refused while any stop has a
name. Since `1796132400000_ride_route_road`, the nullable `route_road` JSONB
column holds the road route; its check (`ride_route_road_valid`) keeps the
shape, the mode, whole-metre distances, the polyline alphabet, the total size
and the leg count in step with `route_plan`, and the API decodes and checks
every point. Rolling it back is refused while any ride has a saved road.
Migration defaults preserve
old rides, including active/completed records. Guarded downgrade locks the table
and refuses a nonempty plan or any positive revision, including an edited plan
that was cleared.

The unit checks are registered in `npm test`. The real SQL checks run in
`npm run test:integration:docker` with the existing isolated PostGIS/Redis fixture.
They exercise both ride modes, current authorization and isolation, SQL
constraints, stale edits, competing edits, lifecycle races, demotion locks,
deferred commit rollback and populated migration handling. The full migration
cycle also applies and removes the new functions and columns.

The service is available through scoped development HTTP and app flows. Planned
coordinate retention/erasure handling remains open. Active rerouting, distance
along the road during a ride and arrival remain later roadmap work.
