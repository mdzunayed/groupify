# ADR-067 — Map tiles from Geoapify's free plan

**Status:** In review. On 2026-12-16 the owner asked for Groupify to be built for free, compared the free map services,
and chose Geoapify's free plan. This selects the tile service that [ADR-005](ADR-005-mapping.md) left open, for the Flutter
app's `flutter_map` maps. Road routes and place search from Geoapify come in later changes; saving a ride's road route on
the server is a database change that still waits for the owner. No backend or database change here.

**Why Geoapify.** It is the one free service compared that gives map tiles, motorcycle and bicycle routes and place search
for a commercial app, as raster tiles the current map can draw. The
[free plan](https://geoapify.com/pricing) allows commercial use in production, needs no card, and gives 3,000 credits a
day at up to 5 requests a second; [4 tiles cost 1 credit](https://www.geoapify.com/pricing-details/). The limits are
soft: Geoapify contacts accounts that keep going over and asks them to upgrade. The planning estimate puts a pilot of
40 rides a month at about 1,700 credits on an average day, with tiles, routes and search all on Geoapify. If riding
outgrows the plan, tiles can move to OpenFreeMap (free, no request limits, vector tiles that need a different renderer)
while routes and search stay on Geoapify. OpenStreetMap's own tile servers are best effort and not for an app's traffic.

**Styles and sharpness.** Route planning uses `osm-bright` and the live ride `dark-matter`, the light and dark maps of
the designs ([map tiles](https://apidocs.geoapify.com/docs/maps/map-tiles/)). On high-density screens the app asks for
Geoapify's `@2x` tiles, one 512 px image for the same area, rather than four normal tiles, so sharp maps cost no extra
credits. flutter_map keeps loaded tiles on the phone for as long as the tile responses allow.

**The key.** Phones and browsers request tiles themselves, so the key ships inside the app as
`--dart-define=GROUPIFY_GEOAPIFY_KEY=...` (`mobile/lib/config.dart`), as any map key does. It is the app's own key: a key
for server use is never put in the app, and the app key is restricted in the Geoapify project (an HTTP Origin filter
with the web app's address once it is hosted; phone apps send no origin, so a misused key is replaced). A value that is
not 16 to 64 letters and digits is refused, so a setting cannot change the tile address. Without a key the maps draw the
earlier coordinate canvas, make no tile request, and leaders add stops by entering coordinates.

**Credits on the map.** The free plan needs "Powered by Geoapify"; the styles need "© OpenMapTiles" and the data
"© OpenStreetMap contributors", each linking to its page, which opens in the browser. As the OpenStreetMap
[attribution guidelines](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines) allow for interactive maps, the
credits show for five seconds when a map opens, then fold into an (i) button that shows them again; a gesture on the map
folds them early. The credits open above the button, so on the live ride the button sits just above the riders button
and the credits stay clear of the talk button. Screen readers hear the credits with each map's description.

**Tile updates.** flutter_map 8.4 reports a map's size after the frame, with the camera of that frame's layout. When the
camera moved in between, as when the live ride fits its route as the map becomes ready, tiles loaded for the reported
camera replaced the sharp ones with blurry tiles from the earlier zoom until the map moved again. The tile layer now skips
size reports whose camera is out of date; the move after them was already reported with the new size.

**Checks.** Tests cover the key rule, the style on each map, `@2x` tiles, the credits (text, folding after five seconds,
on a gesture and with the button) and their place on the live ride, and the skipped size reports. A browser build with a
placeholder key, with stand-in images served in place of Geoapify's tiles, showed each map requesting its style at `@2x`
and the live map keeping its tiles at the fitted zoom. No real Geoapify tile was loaded in that environment.

**Open.** A check with the real key on Android, iOS and the web; the HTTP Origin filter once the web app has an address;
road routes and place search from Geoapify; saving road routes on the server (a database change for the owner to
approve); offline tiles (tiles already shown are now kept for 30 days, [ADR-081](ADR-081-offline-routes.md)).

**Reversibility.** The tile service is one URL template and one credit line (`mobile/lib/widgets/map_imagery.dart`).
Another raster service means changing those two; without a key the app works as it did before.
