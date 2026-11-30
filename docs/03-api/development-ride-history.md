# Development participant ride history

`GET /v1/communities/{communityId}/rides/history` returns up to 50 completed rides that the current active account joined, provided it still belongs to the community. Use `?after={lastRideId}` for the next page. Results sort by completion time, newest first. Responses have `Cache-Control: no-store` and the normal request ID. The response has `role`, `rides` and `nextCursor`; each ride entry has `ride`, `durationSeconds`, `destination` and `breakpointCount`.

`durationSeconds` is derived from stored start and end wall-clock timestamps. `destination` and `breakpointCount` reflect the saved route plan. The endpoint does not return a recorded path, distance, speed or past location samples. Revoked community membership denies access even if the account joined the ride previously. The unfiltered community ride list follows its existing current-member access rule.

`GET /v1/communities/{communityId}/rides/history/stats` uses the same access rule and returns `{ "completedRides", "totalDurationSeconds", "latestRideAt" }` across all joined completed rides in that community, independent of page size. With no completed rides, the values are `0`, `0` and `null`. Duration is stored wall-clock time, not moving time. The endpoint accepts no query parameters.
