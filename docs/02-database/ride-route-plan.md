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

Replacement accepts exactly these fields.

```ts
{
  expectedRevision: 0,
  destination: { latitude: 23.8, longitude: 90.4, name: "Lakeview Point" },
  breakpoints: [
    { latitude: 23.7, longitude: 90.3, name: "Riverside Cafe" },
    { latitude: 23.75, longitude: 90.35 }
  ]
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

The result contains `id`, `communityId`, `revision`, `destination` and
`breakpoints`. The service returns a point's `name` only when it has one; HTTP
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
name. Migration defaults preserve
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
coordinate retention/erasure handling remains open. Map/routing providers,
geometry, active rerouting and arrival remain later roadmap work.
