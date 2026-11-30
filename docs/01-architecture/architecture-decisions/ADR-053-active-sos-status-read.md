# ADR-053 — Current participant active SOS status

**Status:** In review. This read path does not activate or deliver an SOS alert.

An active ride participant can read unresolved SOS records for that ride under the existing active-account, current-community and current-participation boundary. This includes a rider who joins after activation, so an unresolved emergency remains visible to the current ride. The endpoint returns the triggering account ID, activation time and active state, but no precise location, contact details, recipient list or delivery/read status. Resolved records disappear from this active view; retained history and resolution remain separate work. A cursor remains usable after its referenced emergency is resolved so paging can continue without reusing another ride's cursor.

The rider screen checks this endpoint while the ride is open and foregrounded, and clears stale status when backgrounded or when a check fails. A failed check is visibly different from an empty successful result. This polling view is not a push or receipt mechanism and is not evidence that intended recipients received an alert. Public activation remains withheld until an actual alert delivery path and offline pending confirmation are implemented.
