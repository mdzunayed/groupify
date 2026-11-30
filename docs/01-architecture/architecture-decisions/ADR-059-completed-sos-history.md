# ADR-059 — Joined-rider access to completed SOS history

**Status:** In review. The owner has not yet answered the broader emergency-history audience question. This implements the narrow joined-rider case first.

A current active account and community member can read SOS records for a completed ride only when that account has a historical participation row for the ride. A Leader or Co-leader role alone gives no access. The service checks the ride's community, completed state and caller participation before paging up to 50 records by activation time and ID. An unknown or differently scoped cursor returns an empty page; a nonparticipant gets a scoped not-found result. Leaving a ride does not erase historical participation, while losing current community membership closes access.

History returns trigger and resolution account IDs and times, including any still-unresolved record. It omits linked location, request keys, recipient snapshots and delivery state. Detailed location remains under its separate 30-day rule and is not copied into emergency history. The completed-ride screen loads history on rider action and clears the displayed records on backgrounding or failed refresh.

The history retention duration, legal-hold authority, manager access beyond joined participants, actor deletion handling and device validation remain open. These need policy decisions before P12 acceptance.
