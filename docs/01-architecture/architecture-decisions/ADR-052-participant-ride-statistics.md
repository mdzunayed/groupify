# ADR-052 — Participant completed-ride statistics

**Status:** In review.

`GET /v1/communities/{communityId}/rides/history/stats` uses the same active-account, current-community and explicit historical participation boundary as [ADR-051](ADR-051-participant-ride-history.md). It aggregates all completed rides the account joined in that community, regardless of history page size. The response contains completed ride count, summed nonnegative whole seconds between stored start and end timestamps, and the latest completion time. No completed rides produces zeroes and a null latest time.

The duration is based on wall-clock timestamps and is not moving time. The endpoint does not infer distance, speed, visited places, GPS track or activity from location samples. Counts and duration are converted to JSON safe integers; an unrepresentable value fails the request instead of returning a rounded number. This is a basic historical summary, not a billing, fitness or safety metric.
