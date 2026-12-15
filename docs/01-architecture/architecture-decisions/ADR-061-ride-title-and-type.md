# ADR-061 — Ride title and ride type

**Status:** In review. The owner approved adding these two fields on 2026-12-15 so the Create Ride screen (design 08) can save what it shows.

`POST /v1/communities/{communityId}/rides` accepts two optional fields next to the existing immediate or scheduled intent:

- `title`: free text. The server applies Unicode NFC, trims surrounding whitespace and then requires 1 to 80 code points with no control or lone surrogate characters. An empty or whitespace-only title is refused rather than stored as null, so a client sends no `title` when the leader leaves the field empty.
- `vehicleType`: exactly `motorcycle` or `bicycle`.

Both are stored on the ride row (`rides.title`, `rides.vehicle_type`) with database checks that repeat the limits. Rides created before this change, and rides created without the fields, return `null`. The creation receipt and every ride summary (`GET /rides`, `GET /rides/{rideId}`, completed history) always include both keys.

The fields are descriptive only. They grant no permission, select no participants and change no lifecycle, tracking or SOS behaviour. A ride title is shared community content in the same way as a community name: it stays with the ride when the creator's account is erased and is removed when the completed ride is purged under shared-history retention.

Both fields are part of the keyed creation intention. A retry with the same `Idempotency-Key` must repeat the same title and type after normalization or it conflicts with 409. Receipts recorded before this change hold no title or type and match only an untitled, untyped retry.

Editing a title or type after creation is not part of this change. Participant counts and a leader summary, which the plan lists with these fields under B3, are still open because they need their own privacy review.

The down migration refuses to run while any ride has a title or type.
