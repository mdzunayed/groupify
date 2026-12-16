# Development ride workflows

Status: P7 implementation in review. The [OpenAPI contract](openapi.json) is authoritative for exact payloads, headers and errors; [ADR-028](../01-architecture/architecture-decisions/ADR-028-community-ride-workflows.md) records the permission and event rules.

All routes require the current verified development Bearer session and an active mapped account. The verifier is disabled by default and unavailable in production. Authentication does not create an account. Members can list/read rides and planned routes. Current Leaders and Co-leaders can create drafts, replace draft routes and start/end rides. Current members can explicitly join/leave active rides. Roles are inherited from current community membership. Neither creation nor joining starts tracking or other active communication.

| Endpoint under `/v1/communities/{communityId}` | Result |
| --- | --- |
| `GET /rides` and `GET /rides/{rideId}` | Newest-first paginated metadata, own current joined state and `participantCount`: riders on an active ride now (joined, still members, active accounts), everyone who joined a completed ride, 0 for a draft ([ADR-072](../01-architecture/architecture-decisions/ADR-072-rider-and-member-counts.md)) |
| `POST /rides` | Immediate or scheduled draft with optional UUID `Idempotency-Key` |
| `GET /rides/{rideId}/route` | Optional destination, ordered breakpoints, route revision and `road`; each stop has `name`, null when unnamed, and `road` is null when the route has none |
| `PUT /rides/{rideId}/route` | Complete draft-only replacement using `expectedRevision`; each point may carry an optional `name`, and the optional `road` (one leg per pair of consecutive stops) is saved with the stops, while a replacement without it clears it ([ADR-070](../01-architecture/architecture-decisions/ADR-070-road-routes.md)) |
| `POST /rides/{rideId}/start` and `/end` | Explicit idempotent lifecycle transitions |
| `POST /rides/{rideId}/join` and `/leave` | Explicit active-only participation |
| `GET /ride-events` | Baseline cursor or up to 50 committed created/started/ended events after a decimal cursor |

All successful reads and writes return correlated JSON with `Cache-Control: no-store`. Invalid selector/body values, unavailable membership, state conflicts and database/provider failures use the existing safe error envelope. A missing or differently scoped ride returns 404 after community authorization. Query parameters are limited to the documented cursor on collection reads. Bodyless reads and exact command payloads reject caller-supplied role, actor, state, participant and tracking selectors.

The client requests the event baseline before loading a community's ride list. Foreground polling then follows the cursor; it drains `hasMore` pages and shows lifecycle updates with a link to current detail. Polling failure is shown without claiming push or device delivery. A later P11 notification transport can consume the durable server state, subject to its own authorization and delivery model.

Creation also accepts an optional `title` (1 to 80 code points after NFC and trimming) and an optional `vehicleType` (`motorcycle` or `bicycle`); every ride payload returns both, as `null` when unset. They are descriptive only and are part of the keyed creation intention ([ADR-061](../01-architecture/architecture-decisions/ADR-061-ride-title-and-type.md)). Scheduled creation requires a canonical UTC millisecond instant in the future according to the database clock. Both modes require explicit start. A keyed creation retry returns its original draft receipt even after the ride advances; the client reads detail for the current state. Reuse with a different intention conflicts. Unkeyed POSTs remain independent creations. Route writes are whole-plan and revision checked. After an uncertain command outcome the app requires refresh before another command.

The broader repository now has development location, chat and SOS flows documented in their own API records. Production identity, auto-start, cancellation/reopening, active rerouting, background location, audio PTT, push alerts, member invitations and deletion remain unfinished. Historical participation rows are not current active capability. Physical-device MongoDB login and ride evidence remain required for release.
