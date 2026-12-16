# ADR-027 — Internal ride destination and breakpoints

Implementation direction in review, dated 2026-11-23. PR-07 requires rides to
represent routes and breakpoints. The latest P7 handoff identifies destination
and breakpoint representation as the next increment.

Use an optional destination and an ordered array of breakpoint coordinates.
Each point has numeric WGS84 latitude and longitude. Latitude spans -90 through
90 and longitude spans -180 through 180. Preserve precision, repeated points and
caller order. A null destination and empty breakpoints represent an empty plan.
This representation describes planning intent. Provider selection, computed route
geometry, navigation instructions and arrival behavior require subsequent work.

Reuse current community ride-management authorization for internal reads and
replacement. Restrict replacement to drafts and retain stored plans through
start and completion. The existing lifecycle row lock also serializes route
edits. This draft editing boundary is a reversible implementation choice for
review. Active-ride rerouting policy remains open.

Replace the complete plan atomically with an expected revision. Increment the
revision on every committed replacement, including a clear. Reject stale
revisions with conflict so concurrent managers cannot silently lose an edit.
After an uncertain write outcome, read the current authorized plan and reconcile
before submitting another intention. A matching revision expresses concurrency
control. Every operation also checks current authorization.

Store the plan as validated JSONB alongside a nonnegative integer revision on
the existing ride row. Database constraints enforce the exact object shape and
coordinate bounds. Existing rides receive an empty plan at revision zero.
Downgrade refuses edited plans, including plans subsequently cleared, to preserve
stored intent. The migration retains existing ride and lifecycle metadata.

Acceptance evidence covers actual PostgreSQL authorization, replacement and
clear, order and bounds, conflicts, concurrency with start, demotion locking,
commit rollback, migration preservation and guarded downgrade. Phase acceptance,
app/API exposure and map-provider decisions remain pending. Planned-coordinate
retention and erasure require explicit treatment before broader exposure.

Update, 2026-12-16: each stop may also carry an optional place name, saved and revised with its coordinates
([ADR-069](ADR-069-route-stop-names.md)). The road between the stops, found by the leader's phone with Geoapify, is saved
beside the plan in `rides.route_road` with the same replacement and revision
([ADR-070](ADR-070-road-routes.md)).
