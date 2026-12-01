# ADR-051 — Current-member participant ride history

**Status:** In review.

`GET /v1/communities/{communityId}/rides/history` requires an active account and current community membership, then returns only completed rides that account explicitly joined. A former member cannot use the history endpoint. The ordinary community ride list remains available to current members under the existing P7 rule. History pages order by saved completion instant and ride ID, descending, with a cursor scoped to the same participant and community. An unknown, unjoined or other-community cursor produces an empty page.

Each entry includes the committed ride summary, elapsed wall-clock seconds between its stored start and end, and the saved destination and breakpoint count. These are planned route details, not evidence of travel, distance, speed or actual GPS track. The server reads no detailed location samples for history; existing 30-day location purge remains independent. If legal retention exceptions or broader former-member access are approved later, they need a separate policy and implementation.
