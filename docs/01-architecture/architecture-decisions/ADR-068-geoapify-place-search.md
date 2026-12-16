# ADR-068 — Place search from Geoapify

**Status:** In review. Part of the Geoapify plan the owner chose on 2026-12-16
([ADR-067](ADR-067-geoapify-map-tiles.md)). No backend or database change. The owner also approved saving stop names on
the server; that comes in a later change, and until then a picked place sets only the stop's coordinates.

**Decision.** When the build has the map key, the route planner offers place search with Geoapify's
[address autocomplete](https://apidocs.geoapify.com/docs/geocoding/address-autocomplete/): places in Bangladesh only
(`filter=countrycode:bd`), in English, five results, ranked from the middle of the map (`bias=proximity:` longitude
first, as Geoapify expects). Picking a place sets the destination or a breakpoint, as a map tap does, and moves the map to
show it with the other stops.

**Cost.** Each request costs one credit of the free plan's 3,000 a day. The field waits for three characters and a
0.4-second pause in typing before it searches, and only the latest search shows its answer, so a search typically costs a
few credits.

**Key and privacy.** Search runs on the phone with the app's map key, so no new key ships in the app and the key's
restrictions apply. What the leader types and the middle of the map go to Geoapify; no rider location is read.

**Credits.** The list of places ends with "Powered by Geoapify · © OpenStreetMap contributors": the free plan asks for
the Geoapify credit beside what the service provides, and the places come from OpenStreetMap.

**Failures.** If Geoapify cannot be reached or answers in an unexpected form, the field says search is not available and
offers to try again; the map and coordinate entry keep working. Results are never made up.

**Checks.** Tests cover the request, reading names and addresses, skipping places without a position, failures, the pause
and minimum length, late answers to earlier searches, picking the destination and then a breakpoint, the map moving to
the pick, and builds without a key.

**Reversibility.** Search is one class and one field (`mobile/lib/widgets/place_search.dart`); without a key it is not
shown.
