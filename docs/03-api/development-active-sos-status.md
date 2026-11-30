# Development active SOS status

`GET /v1/communities/{communityId}/rides/{rideId}/emergencies/active` requires a current active account, community membership and active ride participation. It returns `{ "rideId", "emergencies", "nextCursor" }` with up to 50 unresolved SOS records ordered by activation time and ID, newest first. `?after={lastEmergencyId}` continues the page; an ID from another ride or an unknown ID yields an empty page. A cursor from a since-resolved emergency remains valid for paging. The response has no-store and the normal request ID.

Each record has an ID, ride ID, triggering account ID, activation time, `active` state, and null resolution fields. It contains no location, recipient, alert delivery or read evidence. Current active participants see the ongoing status even if they joined after activation; leaving, membership revocation and ride completion close access. This read endpoint is not an SOS activation or alert transport.
