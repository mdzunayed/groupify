# ADR-048 — Internal ride SOS ledger

**Status:** In review. This is an implementation boundary for approved SOS behavior, not a public SOS feature or a delivery claim.

Active ride participants may manually trigger an emergency, and a current community Leader or Co-leader may resolve it. The service records a UUID-keyed activation in a PostgreSQL transaction after checking current active participation. An exact retry returns the same record, including its current resolution state. Resolution checks current community role, scopes the record to the requested ride and community, locks it, and preserves the first resolution receipt. Resolution can still occur after the ride ends so an emergency does not become permanently open solely because a ride completed.

The ledger retains the actor IDs, activation and resolution times, and state. It stores no precise location, alert body or delivery status. Any later location association must respect the separate 30-day detailed-location rule; emergency-history retention duration remains open. The owner approved sending an alert with location marked unavailable when no point exists, and an offline pending attempt that retries automatically while delivery remains unconfirmed. Recipient selection, transport, delivery evidence, retry/expiry details and the public/app confirmation flow are subsequent P12 work. No HTTP controller or rider SOS action is registered in this increment, because storing a record alone would not alert active members.

The migration rejects rollback while emergency history exists. Foreign keys keep each trigger tied to a historical ride participant and each resolver tied to an account; service authorization still checks current access on every operation.
