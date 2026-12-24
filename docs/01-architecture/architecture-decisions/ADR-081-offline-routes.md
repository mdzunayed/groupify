# ADR-081 — Offline routes

**Status:** In review. On 2026-12-24 the owner chose how far "works without signal" goes: keep each ride's route and the
map tiles the phone has already shown, with no tiles downloaded ahead of time. No backend change, no new service, and no
extra Geoapify requests (fewer, in fact).

**Decision.** Rides in Bangladesh often leave mobile coverage on hill roads and highways. A rider who opens Ride Details
or the live ride there should still see where the ride goes: its stops, their names and the road between them.

**Route and ride.** Ride Details and the live ride keep the server's answers for the ride and its route on the phone each
time both load, for any ride that has not finished. When the ride request gets no answer at all (no connection), they
show the copy instead:

- Ride Details says "Offline: saved on this phone" and when the copy was saved, and offers Try again. Joining, leaving,
  starting, Going, editing the route and opening the live ride wait until the server answers. Who is riding is not kept,
  so that section says it could not be loaded.
- The live ride draws the saved route and stops on the map, says it is the copy saved on this phone, and loads everything
  again as soon as the server answers a poll. Sharing still needs the server and says so if it cannot reach it.
- Copies live in the same encrypted store as the account's other rows on the phone
  (`groupify.route.v1.<account>.<ride>`; Android Keystore, iOS Keychain on this device only). Signing out of a closed
  account, or a revoked session, removes them with the rest. The web app keeps them in memory for the open page only.
- A copy is removed when the ride is seen finished, after 30 days, or when more than 20 are kept (oldest first). A copy
  for another community, or one this version cannot read, is ignored and removed. A failure to keep a copy never stops a
  screen from loading.

**Map tiles.** flutter_map 8.4 already keeps tiles on disk, but a tile past the age in its response headers is asked for
again, and without a connection it does not show. The tile layer now keeps tiles the phone has shown for 30 days
(`offlineTileAge`), in up to 300 MB (`offlineTileBytes`), so a map opened offline shows the areas the rider has looked at.
Areas never viewed stay blank offline. Nothing is downloaded ahead of time.

**Geoapify's terms.** Read on 2026-12-24 (terms version 5, pricing and map tile docs), they neither allow nor forbid keeping
tiles on a device, and set no time limit; the only explicit storage grant is for Places results ("Cache/store results
with no limits"). The terms do forbid putting "an unreasonable or disproportionately large load" on Geoapify, which is a
reason not to prefetch. Keeping tiles already shown lowers the load and the credits used. Asking Geoapify to confirm the
30 days is still open; if they ask for less, it is the one constant in `mobile/lib/widgets/map_imagery.dart`. The map
credits stay on every map, offline too.

**Not included.** Downloading a ride's map ahead of time, offline place search or road finding (Geoapify requests), and
keeping participant lists, chat or SOS history offline.

**Checks.** Unit tests cover keeping and reading a copy per account, other communities, the 30-day limit, forgetting a
finished ride, a broken row and the 20-ride limit. Widget tests cover Ride Details and the live ride showing the copy
without a connection, with actions waiting, and the old message when there is no copy. A test checks the tile layer uses
the kept-tile store with 30 days and 300 MB.
