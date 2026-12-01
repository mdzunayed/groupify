# ADR-055 — Scoped emergency resolution control

**Status:** In review. Public SOS activation and alert delivery remain separate work.

A current community Leader or Co-leader can call `POST /v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/resolve` with an empty JSON object or no body. The server checks current role, ride and emergency scope, locks the record, and returns its first committed resolution receipt on repeated calls. A Member cannot resolve. The same idempotent route remains available after the ride completes so an emergency cannot become permanently open solely because the ride ended. Resolution removes the record from the active status read and preserves the ledger history.

The foreground app shows a separate confirmation action only to a current manager who is viewing an active joined ride. An uncertain response leaves the active record visible and asks for a status refresh before retry. The app does not yet expose completed-ride emergency history or resolution controls after ride completion, though the server route supports them. This action does not prove alert delivery or human acknowledgment.
