# Development ride location consent

Status: P9 consent foundation in review. See [ADR-030](../01-architecture/architecture-decisions/ADR-030-ride-location-consent-boundary.md) and the [OpenAPI contract](openapi.json).

`GET /v1/communities/{communityId}/rides/{rideId}/location-consent` returns the current account's own consent state. It requires an active mapped account and current community membership. A missing consent row returns `false`.

`PUT` at the same path accepts exactly `{ "consented": true }` or `{ "consented": false }`. Granting requires a current active ride participant and current community membership. Revoking requires current community membership and is allowed after leaving or completion. A safe retry of the same state does not reset its stored time. Both methods return only `rideId`, `communityId` and `consented`, with no-store and a request ID. Calls are authenticated through the existing disabled-by-default, non-production development verifier. Invalid bodies/query selectors, wrong content type, missing scope, denied participation and inactive rides use the documented safe errors.

Leaving the ride, ending it, removing membership and account deactivation revoke an existing grant in SQL. Rejoining/reactivation requires another explicit grant. This endpoint does not request device permission, activate GPS, upload data, transmit live location, or prove remote receipt. Future location APIs must use the internal `withConsent` guard and the Android client must separately obtain OS permission at a truthful user action.
