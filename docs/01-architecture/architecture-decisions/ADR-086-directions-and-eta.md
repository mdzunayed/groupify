# ADR-086 — Turn-by-turn directions and ETA from Geoapify

**Status:** In review. On 2026-12-19 the owner approved using Geoapify, already the app's map, search and road-route
provider ([ADR-067](ADR-067-geoapify-map-tiles.md), [ADR-068](ADR-068-geoapify-place-search.md),
[ADR-070](ADR-070-road-routes.md)), for directions and arrival time too (OD-05, "go"). No new provider, key or server
change.

**Decision.** On the live ride, each rider's phone asks Geoapify's Routing API for directions along the saved route, one
request for each leg between consecutive stops, once each time the live screen opens a route that has a planned road.
It uses the app's own map key and the ride's road mode (motorcycle or bicycle). The answer's steps give each instruction
("Turn left onto Mirpur Road") with its length and Geoapify's usual travel time.

- **Where the rider is.** The position on the road comes from [ADR-071](ADR-071-live-road-distances.md), measured along
  the saved road. Each leg's steps are scaled to the saved leg's length, so the next instruction and the distance to it
  line up with Remaining.
- **Next turn.** The Navigation tab shows the next instruction and how far ahead it is ("In 350 m", "In 1.2 km",
  "Now"). The last instruction of each leg becomes "Arrive at" the stop's name, so a breakpoint is not called the
  destination.
- **ETA.** The time left is Geoapify's travel time for the road still ahead, shown as a duration ("25 min"). The screen
  says it is an estimate, and "About these numbers" says it does not know traffic, stops or the group's pace.
- **Off the road**, or where ADR-071 cannot place the rider, there are no directions or ETA, and the screen says so.
  Without a planned road, or in a build without a map key, there are none either. If Geoapify fails, the screen says
  directions could not be loaded and keeps showing distances.

**Cost.** One credit per leg, per rider, per opening of the live screen. A ride with 4 legs and 20 riders costs about 80
credits each time everyone opens it, against the free plan's 3,000 a day shared with route planning. Directions are not
asked for again while the screen stays open. If use grows, the road and steps can be saved with the route instead
(a backend change), so riders ask for nothing.

**Not included.** Voice guidance, rerouting from where the rider is, traffic-aware times, and an arrival clock time.
Instructions are in English, as Geoapify gives them.
