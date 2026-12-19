# Roadmap implementation status

This is a snapshot of evidence in the repository and current development environment, not the live [project tracker](https://docs.google.com/spreadsheets/d/1b__35uk0LqXWKjUfO9_TMHCadurFBflXbuVo4U0YQss/edit). The tracker was inaccessible when the original snapshot was prepared; Drive reads succeeded on 2026-11-13. Phase acceptance belongs to the product owner; a branch or passing check alone does not mark a phase complete.

| Phase | Repository evidence and current status |
| --- | --- |
| P0 — Product specification | **In review:** requirements, feature matrix, business rules, journeys, assumptions, risks, and open decisions are documented. The owner confirmed Expo/React Native, the planning population, background GPS, legal-retention baseline, and starter permissions. Detailed role assignment and other decisions remain open. |
| P1 — Research and architecture | **In progress:** the owner approved a NestJS modular monolith and has now requested MongoDB account authentication for development; architecture and ADRs are documented. Hosting, production OTP, maps, PTT transport, and other choices remain unapproved. PTT and background-GPS physical-device proofs have not been run. |
| P2 — Development foundation | **In review:** locked Node26.13.0 installs, CI, app/backend checks and Android JS export exist. Scoped security overrides and SDK58 alignment passed hosted checks; nine low unpatched Jest/deepmerge audit graph entries remain, zero moderate/high/critical. See [security](../06-testing/dependency-security.md), [alignment](../06-testing/expo58-patch-alignment.md) and the [branch evidence index](review-branches.md). No APK/live identity/device acceptance. |
| P3 — Design system and app shell | **In progress, implemented slices in review:** approved vector/launch PNGs, light tokens/contrast, bundled Inter, reusable buttons/fields/notices, a real community summary on Home, protected navigation and text-profile UI. The supplied ride UI video informed image-first screens, staggered reduced-motion-aware entrances, card hierarchy and bottom navigation; see the [adaptation](../design/video-reference-adaptation.md). Physical-device accessibility/rendering remains unfinished. |
| P4 — Backend foundation | **In progress:** health/readiness, PostGIS/Redis/MongoDB/migrations, safe correlated HTTP, OpenAPI0.19, module/process boundaries, pinned non-root container and default-off diagnostic WebSocket are in review. Current local validation has 74 backend checks and 162 real integration cases; actual-image readiness has been checked in both configured and unconfigured modes across recent increments. Redis fanout, production rate policy and deployment remain unfinished. |
| P5 — Authentication and rider profiles | **In progress:** MongoDB development login/test OTP, revocable sessions, own text/photo profile, deactivation/recovery, opt-in deletion request, local MongoDB/PostGIS erasure and scheduled retention commands are implemented in the working branch. Clerk is removed from runtime. Deployment backups and restore suppression, partial erasure under scoped holds, production identity, Bangladesh legal review, supervised scheduling and physical Android proof remain. See [Phase 5 status](phase5-completion.md); no phase acceptance. |
| P6 — Communities | **In progress:** atomic community creation, owner-approved active-rider creator eligibility, initial Leader, own-community discovery and joining public communities from Discover ([ADR-083](../01-architecture/architecture-decisions/ADR-083-public-communities.md)) now have development HTTP/app flows, and so do leaving, removal by a Leader or Co-leader and 7-day invite codes ([ADR-085](../01-architecture/architecture-decisions/ADR-085-leave-remove-invite.md)). Role changes, succession (so a Leader cannot leave yet), request-to-join, full audit and shared-data deletion remain unfinished. No phase acceptance. |
| P7 — Rides | **Implementation in review:** immediate/scheduled creation, destinations and ordered breakpoints, current-member read/join/leave, inherited roles, explicit start/end, durable lifecycle event feed and foreground app notices are implemented. Active-participant capability checks deny inactive/left/revoked contexts. Live identity, native device and owner acceptance remain unverified. See [ADR-028](../01-architecture/architecture-decisions/ADR-028-community-ride-workflows.md). |
| P8 — Maps and route planning | **In progress:** MapLibre Android waypoint preview and map-point selection are being integrated with the P7 draft route. Road geometry, geocoding, licensed imagery, cache/offline access, provider costs and physical-device validation remain open. Turn-by-turn directions and an estimated ETA along the planned road now come from Geoapify on the live ride ([ADR-086](../01-architecture/architecture-decisions/ADR-086-directions-and-eta.md)). |
| P9 — GPS and live location | **In progress:** explicit consent, guarded sample ingestion, manual 30-day purge, Android foreground sharing, encrypted pending retries, adaptive foreground watcher hints and current rider location view are in review. Background service/GPS, durable offline sync, licensed basemap, device proof and deployed purge scheduling remain undone. |
| P10 — Walkie-talkie / PTT | **In progress:** an internal single-speaker control slot, fencing and owner-approved Leader/Co-leader interruption of a Member are in review. Development floor-control routes and the Flutter PTT screen (floor control only, no voice; [ADR-063](../01-architecture/architecture-decisions/ADR-063-ptt-floor-control-http.md)) are in review. Audio transport, media enforcement, peer priority, disconnect recovery and device evidence remain open. |
| P11 — Group chat and notifications | **In progress:** current participants have development text, Leader announcement and explicit-recipient receipt APIs over an ordered ledger. The foreground rider view acknowledges client delivery, offers a deliberate read action and lets senders inspect aggregate counts. Android encrypted persist-before-send, multiple pending drafts and bounded foreground replay are in review; background sync, WebSocket/FCM, production identity and device evidence remain open. |
| P12 — Emergency SOS | **In progress:** a scoped development activation receipt, active-participant emergency ledger, intended-recipient snapshot, optional consented sample reference and current Leader/Co-leader resolution route/control are in review. A joined Android rider can confirm SOS and persist a keyed request in an encrypted queue for automatic foreground retry. Current active participants can read unresolved status and an eligible last-known point or an explicit unavailable marker in the foreground rider view. Intended recipients can submit a foreground app acknowledgement; the triggerer can inspect aggregate app acknowledgments without a human-read or push-delivery claim. Current members who joined a completed ride can open its location-free SOS history. Background/recipient alert transport, device proof, history retention policy and full offline delivery remain open. |
| P13 — Ride completion and history | **In progress:** existing durable end-ride transition and completed records feed paginated history and exact all-page totals for current community members who explicitly joined each ride. Saved route summary and wall-clock duration use no detailed location samples. Scheduled/legal retention cleanup, device evidence and owner acceptance remain open. |
| P14–P16 — Subscriptions through release | **Not started:** provider, product and release evidence remain dependencies. |

See [open decisions](../00-product/open-decisions.md), the [architecture decision index](../01-architecture/architecture-decisions/README.md), and the [device validation plan](../01-architecture/device-validation-plan.md) for the specific gaps. Update this snapshot as work progresses and reconcile it with the live tracker when access is available.

## Latest task

See the newest dated entry for `task/p5-retention-policy-contract` and the
[review branch index](review-branches.md). Entries below are
historical commit snapshots; later recorded hosted results supersede their earlier
pending CI statements. Implementations remain in review; acceptance belongs to the owner.

## 2026-12-19 — Phone sign-in

The phone/SMS OTP row (B13) is built ([ADR-084](../01-architecture/architecture-decisions/ADR-084-phone-sign-in.md)), after
the owner approved "Phone/SMS login code" (OD-04, partly resolved). The owner chose a provider-neutral sender for now and
kept username login alongside. Riders sign in or sign up with a mobile number and a code. A new number picks a name and
username and gets an account without a password, which deactivates, requests deletion and recovers with codes to its
phone. Username accounts can add a number in Settings. Codes go through `PhoneCodeSender`. Its only implementation, the
development sender, sends nothing and accepts 222222, so no SMS provider or cost is chosen. A number gets one code per
30 seconds and five an hour. MongoDB `accounts` gains an optional, uniquely indexed `phone`, and `passwordHash` becomes
optional. A new `phone_challenges` collection never stores the code. PostgreSQL is unchanged. The log in screen leads
with phone (design 03) and keeps "Use username and password instead".
Backend unit checks (107) passed. The two SIGTERM process checks fail on Windows as before. The four new phone database
checks passed against disposable PostGIS and MongoDB. The first run found that the new check left a MongoDB connection
open, so its file never exited; that is fixed and re-run. On this machine PostGIS needs more than the script's
60 seconds to start, so the run polled for readiness. MongoDB needs about 1.8 seconds to create each collection, so
the first sign-up on a fresh database times out at the 3-second socket limit. That fails "registration initializes a
brand-new Mongo database", and the erasure check when it runs first. The previous index set times out the same way, so
this is not caused by the new collection, though the new collection adds to that first start-up. The full run passed
204 of 210 checks. Apart from those MongoDB time-outs and the phone file before its fix, the other failures were a
ride-chat 503 and leftover rides, as in earlier entries. App tests (230) passed, and `flutter analyze` is
clean.

## 2026-12-19 — Public communities: Discover and join

B10 is built ([ADR-083](../01-architecture/architecture-decisions/ADR-083-public-communities.md)), after the owner approved
"Discover and join public communities" (OD-14, partly resolved). A new `communities.visibility` column is `private` for
every community until its Leader makes it public with `PUT /v1/communities/{communityId}/visibility`.
`GET /v1/discover/communities` lists public communities the rider is not in, searched by name, 50 to a page, and
`POST /v1/communities/{communityId}/join` makes the rider a Member. A private community answers like an unknown one.
`/v1/me/communities` now includes `visibility`. Groups' Discover tab, which said "Coming soon", lists, searches and joins
public communities. Community Details says whether the community is public or private, and the Leader's menu switches it.
Leaving a community, invitations to private communities and request-to-join are not included.
Backend unit checks passed except the two SIGTERM process checks, which cannot pass on Windows. The seven new database
checks passed against a disposable PostGIS. PostGIS took more than the script's 60 seconds to start on this machine, so
the run used a longer start-up wait. They found that a public community whose members are all deactivated has 0 members,
and the contract now allows that. The other database failures in that run were MongoDB 503s and leftover rides, as in
earlier entries. The `ride-workflows` check was updated for the new `visibility` field but not re-run on its own: the
last full run overlapped unrelated edits to the sign-in contract and proves nothing either way. App tests (217) passed.

## 2026-12-19 — Community activity and the Home bell

B8 is built ([ADR-082](../01-architecture/architecture-decisions/ADR-082-community-activity.md)). `GET /v1/me/activity`
lists what happened across the rider's communities, newest first, 20 to a page: rides planned, started and ended, from
the existing ride events, and announcements (B7). Each item says whether the rider did it themselves. No database
change. Home's Community Activity reads it, one line per ride plus each announcement. The bell now opens an Activity
list with every item, and shows a dot for anything new since the rider last opened that list on this phone. That time is
kept only on the phone, with the account's other encrypted rows. A line opens its ride, or an announcement opens its
community's Announcements tab. Groups' unread dots, push and server read status are not included. Backend unit checks
passed except the two SIGTERM process checks, which cannot pass on Windows. The new activity database checks, the
announcement checks and the ride workflow checks passed against a disposable PostGIS. They found and fixed a B5 bug: a
finished ride from a community the rider had left still worked as a history cursor. App tests (207) passed.

## 2026-12-19 — Community announcements

B7 is built ([ADR-081](../01-architecture/architecture-decisions/ADR-081-community-announcements.md)), after the owner approved
"Leader/Co-leader post, members read" (OD-15, partly resolved). `POST` and `GET /v1/communities/{communityId}/announcements`
let Leaders and Co-leaders post a title and text that every member reads, newest first, 20 to a page; a retried post
returns the first one. A new `community_announcements` table holds them; an erased rider's announcements are deleted.
Community Details shows the newest one on Overview and all of them on a new Announcements tab, with a post sheet for
Leaders and Co-leaders. Editing, removal, push and Home's activity (B8) are not included. Backend unit checks passed except the two SIGTERM
process checks, which cannot pass on Windows. The four new database checks passed against PostGIS. Five other database
checks failed on this machine (MongoDB and connection timeouts, then leftover rides). They fail the same way on the
previous commit, so this change did not cause them. The B5 "my rides" history check also failed, at its cursor
assertion. App tests (200) passed.

## 2026-12-19 — My rides across communities

B5 is built ([ADR-080](../01-architecture/architecture-decisions/ADR-080-my-rides.md)). `GET /v1/me/rides`,
`/v1/me/rides/history` and `/v1/me/rides/history/stats` read the rider's live and planned rides, finished rides and
totals across every community they belong to, in one request each. The Rides tab, Home and Profile use them instead of
one request per community, so they no longer stop at 10 communities; long lists load more with "Show more rides". No
database change. Backend unit checks passed except the two SIGTERM process checks, which cannot pass on Windows. App
tests (194) passed. The new database checks were not run locally (Docker was not available); they run in CI.

## 2026-12-16 — Saved routes

Saved Routes, the last item on the owner's feature list, is built ([ADR-078](../01-architecture/architecture-decisions/ADR-078-saved-routes.md)).
A rider saves a ride's route from its Route tab under a name, sees their saved routes in Profile › Saved Routes (which
said "Coming soon") and can delete them, and planning a ride offers "Use a saved route", which fills in the stops and
their road. A new `saved_routes` table reuses the ride route checks, keeps at most 50 per rider, is deleted on erasure,
and refuses rollback while any route is saved. Backend unit (94) and database (189) checks and app tests (187) passed; the
container smoke check runs in CI.

## 2026-12-16 — Recorded ride distance

The owner chose to record ride distance next ([ADR-077](../01-architecture/architecture-decisions/ADR-077-ride-distance.md)).
When a ride ends, the server measures each rider's distance from the points they shared, with the live screen's jitter
rule and limits on uncertain points and impossible jumps, and keeps it in a new nullable `ride_participants.distance_m`
column (rollback refused while any is recorded). Ride history and statistics return the rider's own distance and total.
Profile's km tile now shows the total instead of "—", with a caption on which rides it covers, and past ride cards show
the distance. Backend unit (91) and database (185) checks and app tests (180) passed; the container smoke check runs in
CI.

## 2026-12-16 — "Going" on planned rides

The owner chose "Going" on planned rides next ([ADR-076](../01-architecture/architecture-decisions/ADR-076-ride-going.md)).
A new `ride_going` table records the members who say they are coming to a ride that has not started; its rollback is
refused while it holds answers, and its rows are removed when the ride starts or the account is erased. New `PUT` and
`DELETE` routes mark and clear the answer. A planned ride's count and participant list now cover the riders going.
Ride Details has "I'm going" and "Can't make it", the Rides cards and Home read "18 going" or "You and 17 others going",
and My Rides includes planned rides the rider is going to. Backend unit (86) and database (184) checks and app tests
(176) passed; the container smoke check runs in CI.

## 2026-12-16 — Crown and rider count on the ride screens

Compared with designs 09–12, the Leader's mark beside a name is now the design's gold crown, drawn in the app, on Ride
Details, the community member list and ride participant lists. Push-to-talk's subtitle adds the number of riders on the
ride ("Sunday Hills Ride · 3 riders"); the design's "18 connected" would need voice presence, which does not exist, so
it counts riders instead. No backend change. App tests (171) passed.

## 2026-12-16 — "Joined" month on Profile

Profile now reads "Motorcycle rider · Joined Jan 2024" under the name, as design 13 shows "Rider · Joined Jan 2024".
The rider's own profile response gains a read-only `memberSince`, the month (UTC) their account was created, taken from
the existing account row with no database change. The vehicle moved to its own line below. Other riders never see the
month. Backend unit (86) and database (183) checks and app tests (170) passed; the container smoke check runs in CI.

## 2026-12-16 — Community description

With the owner's approval, communities gain an optional description
([ADR-075](../01-architecture/architecture-decisions/ADR-075-community-description.md)). This adds one nullable column, and
its rollback is refused while any description is set. Leaders and Co-leaders write it through a new route, and members
read it with their community list. The community page shows it under the name as in design 06, with an "Add a
description" or "Edit description" sheet for Leaders and Co-leaders. Backend unit (86) and database (183) checks and app
tests (167) passed; the container smoke check runs in CI.

## 2026-12-16 — Ride Leader on Ride Details

The owner chose to show the rider who planned a ride as its Ride Leader
([ADR-074](../01-architecture/architecture-decisions/ADR-074-ride-leader-label.md)). The ride participant list now also
names the planner, under the same visibility rule, with no database change. Ride Details' Overview opens with the design's
Ride Leader card, and "Your Community" moved below the breakpoints. It is a label only and grants nothing. Backend unit
(86) and database (182) checks and app tests (164) passed; the container smoke check runs in CI.

## 2026-12-16 — Riders' names and pictures within their community

Members of a community can now see each other's display names and pictures, and nobody else can
([ADR-073](../01-architecture/architecture-decisions/ADR-073-member-names.md)). The owner chose "Yes, within the
community" for this. New read-only routes list a community's members, return a member's
picture, and list a ride's riders under the same rules as its count. There is no database change. The community page
gains the design's "Members (n)" chip. Ride Details has the design's Overview, Participants (n) and Route tabs, with
the activity list kept in Overview. The live ride, chat and push-to-talk name riders instead of short codes. Backend
unit (86), database (182) and HTTP checks and app tests (164) passed. The container smoke check could not build its
image here, for the same proxy certificate reason as before; it runs in CI.

## 2026-12-16 — Rider and member counts

Ride summaries now carry `participantCount` and the community list carries `memberCount`
([ADR-072](../01-architecture/architecture-decisions/ADR-072-rider-and-member-counts.md)), counted from existing rows
with no database change. An active ride counts the riders on it now, a completed ride everyone who joined it, and a draft
0, since it cannot be joined yet. The app shows them where the designs do: "18 joined" on Home and Rides, "18
participants" in Ride Details, "Live · 18 riders" and "Participants (18)" on the live ride, and "248 members" in Groups
and on the community page. Backend unit, database and HTTP checks and app tests passed. The container smoke check could
not build its image here, because npm could not verify the network proxy's certificate inside the image build; it runs in
CI.

## 2026-12-16 — Distance along the road on the live ride

On the live ride, a route with a saved road now measures the next stop and the rest of the route along that road, from
the point on it closest to the rider
([ADR-071](../01-architecture/architecture-decisions/ADR-071-live-road-distances.md)). The Navigation tab shows
"Remaining" as in design 10 and the sharing card says "Along the road". More than 250 m from the road, or where the road
passes the rider twice and their direction is not clear yet, both fall back to straight lines and say so. There is still
no ETA or turn-by-turn (decision D9). App tests and a browser check with stand-in tiles and a stand-in road passed.

## 2026-12-16 — Road routes saved with the route

With the owner's approval of the database change, the route follows the road
([ADR-070](../01-architecture/architecture-decisions/ADR-070-road-routes.md)). While a leader plans, the phone asks
Geoapify for the road between each pair of consecutive stops (motorcycle or bicycle roads, from the ride type), after a
short pause in editing and once per leg, and saves it with the stops in the new `rides.route_road` column. The planning
map draws the road and gives each stop's distance "by road"; a road that cannot be found leaves straight lines, says so
and offers "Try again". Ride Details shows the road length and each stop's road distance and draws the road; the live map
draws it under the rider's trail. Live distances to the next stop and the destination stay straight-line, and there is
still no ETA or turn-by-turn (decision D9). Backend unit, database and HTTP checks, app tests and a browser check with
stand-in tiles and roads passed; the container smoke check could not pull its base image here (Docker Hub rate limit) and
runs in CI.

## 2026-12-16 — Stop names saved with the route

With the owner's approval of the database change, each destination and breakpoint can carry an optional place name
([ADR-069](../01-architecture/architecture-decisions/ADR-069-route-stop-names.md)). Picking a place from search names the
stop; a tap on a stop in the planner names, renames or clears it; coordinate entry takes an optional name. Names show in
the planner, on Create Ride, in Ride Details ("1. Riverside Cafe", "To Lakeview Point") and on the live ride ("To
Lakeview Point" under the title, and the next-stop line). The API and the database check apply the same rule as ride
titles, and routes saved before this change are unchanged. Backend unit, database and HTTP checks, app tests and a
browser check with stand-in tiles passed; the container smoke check could not pull its base image here (Docker Hub rate
limit) and runs in CI. Road routes remain next.

## 2026-12-16 — Place search from Geoapify

With the map key, the route planner searches places in Bangladesh as the leader types, with Geoapify's address
autocomplete ([ADR-068](../01-architecture/architecture-decisions/ADR-068-geoapify-place-search.md)). A pick sets the
destination or a breakpoint and moves the map to it. Search waits for three characters and a short pause, shows only the
latest answer, credits Geoapify and OpenStreetMap, and says when it is not available. Stop names are not saved yet; the
owner approved that database change for a later pull request.

## 2026-12-16 — Map tiles from Geoapify

The owner asked for Groupify to be built for free and chose Geoapify's free plan for map tiles
([ADR-067](../01-architecture/architecture-decisions/ADR-067-geoapify-map-tiles.md)). With a Geoapify key in the build
(`--dart-define=GROUPIFY_GEOAPIFY_KEY`), route planning draws the light `osm-bright` map and the live ride the dark
`dark-matter` map, with `@2x` tiles on high-density screens and the Geoapify, OpenMapTiles and OpenStreetMap credits,
which fold into an (i) button after five seconds. Without a key the maps keep the coordinate canvas. The live map no
longer turns blurry when it fits the route as it opens. Tests and a browser check with stand-in tiles passed; no real
Geoapify tile was loaded in this environment. Road routes, place search, saving routes on the server (a database change
for the owner to approve) and device checks with the real key are open. P8 remains In Progress.

## 2026-12-15 — Expo app removed; Flutter checks in CI

The owner chose Flutter on the existing NestJS backend and asked for the Expo app to be removed once the Flutter app
covered it ([ADR-066](../01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)). The five Expo-only features
were built in Flutter first (profile picture, account tools, locations that wait out short outages, battery-saving
location updates, and chat messages kept until the server confirms them), and three smaller ones moved over with the
removal: the Groupify launcher icons and dark
launch screen, the web session kept to its browser tab, and the HTTPS rule for the API address. The Expo source, root
package files, Expo tests and Expo-only images were deleted. CI now runs the backend tests, image smoke test and
integration suite, and for the Flutter app `flutter analyze`, `flutter test`, a web build and an Android debug APK build
with Flutter 3.50.3. Entries below this one that name `src/`, `tests/`, `npm run check` or Expo packages describe the
removed app; its files remain in the git history. Physical-device validation of the Flutter app is still open.

## 2026-12-02 — Phase 5 local erasure and profile photo

Working branch `task/p5-retention-policy-contract` adds a separate deletion
challenge and default-off development request, due erasure with legal-hold and
unresolved-SOS gates, Mongo credential/session deletion, SQL actor redaction,
community succession/archive, own photo storage/deletion and app picker,
per-account Android queue cleanup, and repeated lifecycle/retention commands.
Disposable integration covers account recovery and hold races and
category-scoped shared ride cleanup. See [Phase 5 status](phase5-completion.md)
for remaining work; this is not production or phase acceptance.

## 2026-12-01 — Owner-approved category policy and erasure controls

Branch `task/p5-retention-policy-contract` records the owner's approval of category-specific product periods while keeping Bangladesh legal validation open. It selects deterministic leadership, open-ride, unresolved-SOS, chat-redaction and expiring-hold behavior. A new migration adds cycle-bound erasure jobs and scoped legal holds with fixed deadlines, review dates and guarded rollback. An internal deletion-intent transition creates a pending job atomically; recovery removes that job on every successful SQL activation path. Ordinary deactivation remains distinct and has no job. No public deletion request, erasure worker, media/backup/device receipts or Phase 5 acceptance is claimed.

## 2026-12-01 — Opt-in development lifecycle HTTP

Branch `task/p5-development-lifecycle-api` adds default-off development/test HTTP and app flows for password and purpose-bound test OTP deactivation/recovery. The Profile screen warns that data is retained before deactivation; the sign-in screen offers recovery within the fixed window. Recovery returns no bearer and requires a new sign-in. The OpenAPI contract documents the routes, and a disposable HTTP fixture exercises opt-in, proof failures, revocation, recovery and fresh login. The full 162-case integration suite, 74 backend checks, empty 23-migration cycle, configured production container smoke, root lint/typecheck, 11 Node app checks, 87 Router checks and Android export passed. There is no deletion-success claim or production route. A deployed reconciliation schedule, native device proof, approved category retention, delivered OTP, media/profile policy and Phase 5 acceptance remain open.

## 2026-12-01 — Replay of interrupted deactivation

Branch `task/p5-deactivation-reconciliation` follows the expired-recovery job. A new migration adds blocked `deactivating` state, preserving the original 720-hour cycle while MongoDB is unfinished. The consent and speaker-slot triggers release at that first blocked transition. The internal coordinator finalizes PostgreSQL only after MongoDB has disabled the account. A bounded development command replays a previously accepted cycle with the PostgreSQL row locked, even if its original OTP challenge has expired; recovery cannot start until deactivation finishes. A disposable fixture simulates a process loss after SQL acceptance, expires the OTP, launches the job separately and verifies both stores, denied product access and revoked sessions. The full 161-case integration suite, 74 backend checks, empty 23-migration cycle, configured production container smoke and root lint/typecheck passed. Deployment scheduling, public lifecycle controls, retention approval, erasure and Phase 5 acceptance remain open.

## 2026-12-01 — Bounded expired-recovery reconciliation job

Branch `task/p5-expired-recovery-job` follows the cycle-fenced settlement branch. A development/test-only command scans up to 100 expired PostgreSQL `recovering` cycles per run, takes a job advisory lock, calls the exact Mongo/PostgreSQL settlement, and reports only completed/closed/failed counts. The disposable fixture launches the command as a separate process for both outcomes and confirms a second run has no rows. The full 161-case integration suite, 74 backend checks, empty 22-migration cycle, configured production container smoke and root lint/typecheck passed. A deployment schedule, operational monitoring, public lifecycle flow, retention approval, erasure and Phase 5 acceptance remain open.

## 2026-12-01 — Internal settlement for expired recovery

Branch `task/p5-expired-recovery-settlement` follows the blocked recovery-state branch. MongoDB now records a cycle-bound completion marker on activation and atomically consumes a pending challenge when an expired recovery is closed. The internal coordinator holds the matching PostgreSQL account lock while observing that Mongo outcome, then finalizes the activated cycle or returns the still-inactive account to `deactivated` without changing its original deadline. A retry of the closed cycle does not reactivate it. The disposable cross-store fixture proves both outcomes and old-session rejection. The full 161-case integration suite, empty 22-migration cycle, configured production container smoke and root lint/typecheck passed. A scheduled worker, public account lifecycle, approved category retention, permanent erasure and Phase 5 acceptance remain open.

## 2026-12-01 — Blocked PostgreSQL state during cross-store recovery

Branch `task/p5-recovery-pending-state` follows the verified-login cleanup branch. A new migration adds a `recovering` account state that requires a deletion cycle and denies protected product operations. Recovery moves PostgreSQL from `deactivated` to `recovering` while Mongo is still inactive; only after Mongo activates does finalization set PostgreSQL `active` and clear the cycle. If finalization fails, a new verified Mongo login finalizes the blocked row during bootstrap. A separate fixture cleanup fix removes the test's PostgreSQL mapping, allowing the full empty-database migration chain to roll back and reapply. Focused 24-case Mongo/PostGIS authorization/lifecycle/authentication integration and the empty migration cycle passed. Expired unfinished attempts still need a durable settlement worker before public lifecycle routes; no erasure or Phase 5 acceptance is claimed.

## 2026-12-01 — Verified-login cleanup of a recovered account cycle

Branch `task/p5-recovery-reconciliation` follows the internal coordinator. If Mongo recovery succeeded but PostgreSQL cycle cleanup failed, the next verified Mongo session's account bootstrap now locks the exact mapped active PostgreSQL row and clears the stale cycle. It never activates a deactivated row. A disposable fixture injects a failure after Mongo activation, confirms old bearer rejection and stale SQL state, then logs in again and verifies bootstrap repairs the row; focused account authorization/lifecycle/authentication integration checks pass. The deadline case where PostgreSQL is active but Mongo remains inactive still needs durable reconciliation before a public route. No erasure or Phase 5 acceptance is claimed.

## 2026-12-01 — Internal lifecycle coordinator and partial-failure retries

Branch `task/p5-lifecycle-coordinator` follows the Mongo proof branch. The [internal coordinator](../02-database/account-lifecycle-coordinator.md) sequences purpose-bound proof, PostgreSQL transition and Mongo state/session changes. A disposable cross-store test injects a failure after the SQL deactivation commit and after the SQL recovery transition; both retries preserve the original cycle, and an old bearer remains invalid after recovery. Mongo deactivation now revokes sessions before the inactive-state update so no later step can fail after that state transition. Backend build and focused integration passed. A crash-safe repair mechanism, user-facing routes, erasure, physical-device proof and Phase 5 acceptance remain open.

## 2026-12-01 — Internal development lifecycle proof

Branch `task/p5-development-lifecycle-proof` follows the internal SQL recovery-cycle store. Purpose-bound Mongo challenges now require password and the development OTP before deactivation or recovery; the deactivation challenge is tied to the current session and recovery to the existing cycle. The ordinary login OTP route rejects lifecycle challenges. Internal Mongo completion marks the account inactive and revokes sessions, or revokes all old sessions before recovery activation. A disposable MongoDB/PostGIS fixture exercises the full manual order, including stale-token denial after recovery and five-attempt recovery OTP lockout. Backend unit checks, targeted cross-store integration, root lint/typecheck passed. There is no public route, crash-safe cross-store coordinator, app control, erasure worker or Phase 5 acceptance; see [the proof contract](../02-database/development-lifecycle-proof.md).

## 2026-12-01 — Internal account recovery-cycle store

Branch `task/p5-lifecycle-store` follows the Bangladesh retention draft. A PostgreSQL migration and internal, unregistered store record one 720-hour recovery cycle under the same account/identity row locks used by protected work. A retry preserves the original deadline, recovery checks the database clock strictly before it, and a matching finalization clears the cycle. A focused disposable PostGIS check covers the transition, immediate product-access denial, deadline constraint and expired recovery. No public endpoint, Mongo password/OTP proof, session revocation, erasure worker or Phase 5 acceptance is claimed; [the store contract](../02-database/account-lifecycle-store.md) records the unsafe cross-store cases that orchestration must close.

## 2026-12-01 — Bangladesh category retention proposal

Branch `task/p5-bangladesh-retention-draft` follows the auth guard regression. The owner identified Bangladesh as the jurisdiction and asked for category-specific rules. A [reviewable proposal](../00-product/bangladesh-retention-proposal.md) sets out product periods for accounts/profiles, location, shared rides/chat/SOS, logs and backups, plus the succession and restore conditions needed for erasure. Official legal sources were unreachable through the proxy, so these periods are proposals rather than verified statutory requirements. No deletion worker or phase acceptance is claimed.

## 2026-12-01 — Phase 5 gap reconciliation and auth guard regression

Branch `task/p5-security-gaps` follows the local Windows sign-in fix. The tracker still has T040/T044/T045 open; T041/T042/T043/T046 are development increments in review. The owner approved password plus a fresh test OTP for development deactivation/recovery and category-specific retention rules, but exact shared-record durations/actions are not specified. The [completion path](phase5-completion.md) separates implemented evidence from the remaining lifecycle, erasure, media, production identity and device work. A focused disposable-store regression now checks five wrong OTP attempts lock a challenge, a restarted challenge can verify, and an inactive Mongo account loses session and product access. It does not implement deactivation or erase data.

## 2026-12-01 — Local Windows browser sign-in

Branch `task/p5-windows-local-login` permits loopback HTTP only for Expo web development while retaining HTTPS for native and production. The app now shows a setup notice before collecting credentials when the API address is absent. A PowerShell guide starts MongoDB/PostGIS/Redis, the backend and Expo with exact CORS origins. Disposable local browser registration, test OTP, login, Profile and Rides checks returned successful API responses without page errors; root checks and Android JavaScript export passed. No physical-device or Phase 5 acceptance is implied.

## 2026-12-01 — Fresh Mongo sign-up and real app screen review

Branch `task/p5-full-stack-auth-smoke` follows the SOS acknowledgement summary. A live HTTPS browser check against disposable MongoDB/PostGIS/Redis found that a new Mongo database returned `NamespaceNotFound` while removing a legacy OTP index, making every first registration fail with 503. Auth initialization now accepts Mongo codes 26 (missing collection) and 27 (missing index); a dedicated fresh-database integration case verifies registration and OTP. The browser then verified sign-up, `222222`, login, community creation, ride creation, active ride join, chat opening and profile save with no page errors. Home now shows actual communities, Rides and Profile load on entry, a new profile starts with the Mongo account name, and web tabs stay aligned with the content. Web/iOS show saved waypoints without a fake map, and ride notices use device-facing wording. Root lint/typecheck, 9 Node app checks, 86 Router checks, the focused three-case Mongo integration file, Android JavaScript export, and browser checks at 320px, 390px and 1440px passed. Production OTP, physical-device behavior and later phase acceptance remain open.

## 2026-11-30 — Phase 12 triggerer foreground SOS app receipt summary

Branch `task/p12-sos-ack-summary` follows the Mongo identity alignment branch. [ADR-060](../01-architecture/architecture-decisions/ADR-060-sos-foreground-receipt-summary.md) adds a triggerer-only scoped GET for the send-time intended-recipient count and aggregate committed foreground app acknowledgments. It returns no recipient identities, human-read or push-delivery result. The active SOS view fetches the count on triggerer action and labels the check time. Nontriggering current participants get 404, and loss of active participation closes access. Backend build/74 unit checks, 155 disposable MongoDB/PostGIS/Redis integration cases and the 20-migration empty cycle passed. Root lint/typecheck, 9 Node app checks, 86 rendered Router checks, both production image modes and Android export passed. Actual alert delivery and physical-device evidence remain open.

## 2026-11-30 — Phase 5 Mongo identity fixture and decision alignment

Branch `task/p5-mongodb-identity-alignment` follows the completed SOS history branch. Backend authorization fixtures now use the actual `groupify` / `mongodb-local` namespace, and the process test isolates Mongo configuration instead of retired Clerk settings. Current product decisions and API documentation state the owner's 2026-11-30 MongoDB account correction; earlier provider proposals are marked as historical or superseded. No runtime authentication behavior changes. The backend unit suite passed 74 checks, and the full root lint/typecheck, 9 Node app checks and 85 rendered Router checks passed. The first disposable integration run found one fixture assertion that set the issuer to its new default; the case was corrected to switch provider namespace, and the full rerun passed 154 cases and the 20-migration empty cycle. Both production image smoke modes passed. Production OTP delivery, migration, recovery and physical-device proof remain open.

## 2026-11-30 — Phase 12 completed-ride SOS history

Branch `task/p12-completed-sos-history` follows the foreground SOS queue branch. [ADR-059](../01-architecture/architecture-decisions/ADR-059-completed-sos-history.md) limits history access to a current community member who historically joined that completed ride; manager role alone does not grant it. The scoped GET pages trigger and resolution IDs/times without linked location, request key, recipient or delivery data. The completed-ride screen loads records on request and clears them on failed refresh or backgrounding. The 51-record HTTP case verifies two pages, nonparticipant denial, membership loss and no location payload. Backend build and 74 unit checks, 154 disposable MongoDB/PostGIS/Redis integration cases and the 20-migration empty cycle passed. Root lint/typecheck, 9 Node app checks, 85 rendered Router checks, both production image smoke modes and Android export passed. The owner has not yet decided whether current managers who did not join should also have history access; retention and legal hold remain open.

## 2026-11-30 — Phase 12 Android SOS confirmation and encrypted pending retry

Branch `task/p12-sos-foreground-control` follows the activation HTTP branch. [ADR-058](../01-architecture/architecture-decisions/ADR-058-android-sos-queue.md) adds a joined-rider confirmation, a dedicated SQLCipher queue scoped to identity/community/ride, and a persist-before-send UUID key. An uncertain send retries automatically while the ride screen is foregrounded, on return to foreground and after reopening. The display distinguishes pending from server-recorded SOS and keeps delivery to other riders **unconfirmed** in both states. Authentication/ride-state rejection pauses replay and preserves the pending key; unavailable encryption prevents sending. The queue stores no location. Six focused tests cover encrypted-store refusal, scoped one-request storage, confirmation, persist-before-send, same-key retry, restart recovery and storage failure. Root lint/typecheck, 9 Node app checks, 84 rendered Router checks and Android JavaScript/assets export passed. Backend code is unchanged from the prior branch's 74 unit and 153 disposable integration cases. Physical Android encryption, background push, guaranteed connectivity and stale pending cleanup remain open.

## 2026-11-30 — Phase 12 development SOS activation HTTP

Branch `task/p12-sos-activation-http` follows the Mongo account expiry correction. [ADR-057](../01-architecture/architecture-decisions/ADR-057-sos-activation-http.md) exposes the existing durable activation transaction through a scoped, strict JSON POST for current active ride participants. A UUID request key gives exact retries the same committed record. The response always reports delivery as **unconfirmed**, even if a manager already resolved the record. The typed app client validates that receipt, but a rider-facing SOS control and encrypted offline queue remain separate work. Existing foreground status polling may show the SOS to riders who have the ride screen open; no background push or alert delivery is proved. Backend build and 74 unit checks, 153 disposable MongoDB/PostGIS/Redis integration cases and the 20-migration empty cycle passed. Root lint/typecheck, 9 Node app checks and 78 rendered Router checks passed. Both production image smoke modes and Android JavaScript/assets export passed.

## 2026-11-30 — Phase 5 Mongo account expiry correction

Branch `task/p5-mongodb-account-ttl-fix` follows the foreground SOS receipt branch. The account collection no longer has a TTL index on the pending OTP timestamp: MongoDB would otherwise delete the entire account when a challenge expires. Startup removes the index left by older development builds. An unverified rider can restart an expired registration challenge with the original username and password, preserving the account and invalidating the old challenge. The disposable Mongo integration test creates the old index before startup and checks its removal, password ownership, restart and old-code rejection. The fixed OTP remains development/test only. Root lint/typecheck, 9 Node app checks and 78 rendered Router checks passed; backend build and 74 unit checks passed. The 152-case disposable integration suite, 20-migration empty cycle and both production image smoke modes passed. Production OTP delivery, account recovery and physical-device proof remain open.

## 2026-11-30 — Phase 12 foreground SOS acknowledgements

Branch `task/p12-sos-foreground-receipts` follows the manager resolution branch. [ADR-056](../01-architecture/architecture-decisions/ADR-056-sos-foreground-acknowledgement.md) distinguishes the trigger, send-time intended recipient and later participant in active status. An intended recipient's foreground app acknowledges displayed SOS status using a bounded, idempotent server receipt; nonrecipients cannot record a receipt, and repeated requests retain the first timestamp. The rider view continues to show SOS if acknowledgement fails and retries while open. This advances T094 without claiming human read, push/background delivery or public activation. Root lint, typecheck, 9 Node app checks, 78 rendered Router checks, backend build, 74 unit checks, 152 disposable MongoDB/PostGIS/Redis integration cases, the 20-migration empty cycle, both production image smoke modes and Android export passed.

## 2026-11-30 — Phase 12 emergency resolution HTTP and manager control

Branch `task/p12-sos-resolution-http` follows the last-known status branch. [ADR-055](../01-architecture/architecture-decisions/ADR-055-sos-resolution-http.md) exposes the existing current Leader/Co-leader resolution rule as a scoped, idempotent HTTP action. It preserves the first committed resolver/time, works after ride completion, and removes resolved records from active status while retaining history. A joined foreground manager sees a separate confirmation control; an uncertain response leaves status visible until refreshed. This advances T097. Completed-ride emergency history UI, public activation, alert delivery, offline retry and device proof remain open. Root lint, typecheck, 9 Node app checks, 77 rendered Router checks, backend build, 74 unit checks, 151 disposable MongoDB/PostGIS/Redis integration cases, the 19-migration empty cycle, both production image smoke modes and Android export passed.

## 2026-11-30 — Phase 12 last-known point in active status

Branch `task/p12-sos-status-location` follows the active-status branch. [ADR-054](../01-architecture/architecture-decisions/ADR-054-sos-status-last-known-point.md) lets the active status read display the triggerer's linked sample only while consent, participation, community membership, account state and the 30-day sample window still qualify. The rider view labels it last-known, shows its capture time and accuracy, and says it is not live. Missing, revoked or purged data is shown as **Location unavailable** while SOS status remains. No new coordinate copy is stored in emergency history. This advances T095/T096 but does not implement on-device SOS capture, public activation, alert delivery, offline retry or device proof. Root lint, typecheck, 9 Node app checks, 76 rendered Router checks and Android export passed. Backend build, 74 unit checks, 150 disposable MongoDB/PostGIS/Redis integration cases, the 19-migration empty cycle and both production image smoke modes passed.

## 2026-11-30 — Phase 12 active emergency status read

Branch `task/p12-emergency-active-status` follows the P13 statistics branch. [ADR-053](../01-architecture/architecture-decisions/ADR-053-active-sos-status-read.md) adds a current active-participant read of unresolved SOS records, including riders who joined after activation. The foreground rider screen polls while joined, shows active status, clears stale data on failure/background and says a visible status does not prove alert receipt. No precise location or delivery evidence is returned. This is partial T096; public SOS activation, alert transport, location rendering, offline retry, resolved history UI and device proof remain open. Root lint, typecheck, 9 Node app checks, 75 rendered Router checks and Android export passed. Backend build, 74 unit checks, 150 disposable MongoDB/PostGIS/Redis integration cases, the 19-migration empty cycle and both production image smoke modes passed.

## 2026-11-30 — Phase 13 completed-ride statistics

Branch `task/p13-ride-statistics` follows participant history. [ADR-052](../01-architecture/architecture-decisions/ADR-052-participant-ride-statistics.md) adds current-member statistics over all completed rides the account joined in that community: count, summed stored wall-clock duration, and most recent completion. The rider view loads these with the history page. The totals do not depend on which page is visible and do not infer distance, speed or movement. T104 is in review; T105 retention scheduling and legal exceptions remain open. Root lint, typecheck, 9 Node app checks, 74 rendered Router checks and Android export passed. Backend build, 74 unit checks, 149 disposable MongoDB/PostGIS/Redis integration cases, the 19-migration empty cycle and both production image modes passed.

## 2026-11-30 — Phase 13 participant ride history

Branch `task/p13-participant-history` follows the P12 location reference. [ADR-051](../01-architecture/architecture-decisions/ADR-051-participant-ride-history.md) adds a current-member, explicit-participant completed ride history endpoint and rider view. Pages use completion time plus ride ID, and show the saved destination, breakpoint count and wall-clock duration. No GPS track, travel distance or speed is inferred. Existing P7 end transitions and durable records cover T100–T101; T102–T103 and authorized access T106 are in review. T104 basic statistics and T105 retention scheduling/legal exception policy remain open. Root lint, typecheck, 9 Node app checks, 74 rendered Router checks and Android export passed. Backend build, 149 disposable MongoDB/PostGIS/Redis integration cases, the 19-migration empty cycle and both owned-store and unconfigured production image modes passed. Native device validation remains open.

## 2026-11-30 — Phase 12 optional emergency location reference

Branch `task/p12-emergency-location-link` follows the intended-recipient snapshot. [ADR-050](../01-architecture/architecture-decisions/ADR-050-sos-location-reference.md) links a new emergency to the triggering rider's newest consented server sample within the existing detailed-location window. It stores no copied coordinates. No qualified sample leaves the link null, matching the owner's instruction to alert with location marked unavailable. The existing sample purge nulls the reference while emergency history survives. T095 is in progress; public alert rendering, on-device SOS location, age labeling and delivery remain open. Backend build, 147 disposable integration cases and the 19-migration empty cycle passed, including no-location, qualified sample, guarded rollback and sample-purge evidence. The actual production image passed both owned-store (readiness 200) and unconfigured (readiness 503) checks with non-root/read-only runtime, development-route denial and clean shutdown. Test-owned Compose resources were removed.

## 2026-11-30 — Phase 12 intended emergency recipients

Branch `task/p12-emergency-recipients` follows the internal emergency ledger. [ADR-049](../01-architecture/architecture-decisions/ADR-049-sos-recipient-intent.md) snapshots other currently joined, current-community, active-account ride members inside the activation transaction. Recipient rows are historical intent only; later delivery must recheck current access and record independent evidence. Exact activation retries preserve the original snapshot. T094 is in progress without an alert transport. Backend build and 146 disposable integration cases passed, including recipient eligibility, snapshot stability, guarded rollback and the 18-migration empty cycle. The actual production image passed both owned-store (readiness 200) and unconfigured (readiness 503) checks with non-root/read-only runtime, development-route denial and clean shutdown. Test-owned Compose resources were removed.

## 2026-11-30 — Phase 12 internal emergency ledger

Branch `task/p12-emergency-ledger-core` follows the video UI branch. [ADR-048](../01-architecture/architecture-decisions/ADR-048-internal-sos-ledger.md) records a server-only SOS activation and resolution boundary. An active participant's UUID-keyed activation persists once; a current Leader or Co-leader can resolve it, including after ride completion. Trigger and resolver actor IDs remain in history. No precise location or recipient delivery claim is stored, and no public SOS route or control is exposed. The owner confirmed no-location alerting and offline pending retry on 2026-11-30. T093, T097 and T098 are in progress; alert delivery, location association, visible status and poor-network evidence are still needed for P12 acceptance. Backend unit checks and a disposable PostGIS/MongoDB/Redis run passed 74 and 145 cases respectively, including the three emergency ledger cases and empty migration cycle. The actual production image passed both owned-store (readiness 200) and unconfigured (readiness 503) checks with 17 migrations, non-root/read-only runtime, development routes denied and clean shutdown. Docker cache space and the environment proxy CA were required for the local image build; test-owned Compose resources were removed.

## 2026-11-30 — Video reference UI adaptation

Branch `task/video-inspired-ride-ui` adapts the supplied 18-second ride UI reference to Groupify's blue identity and real data. Home and sign-in use the rider panorama from the Groupify design sheet; communities and rides have selectable cards and clear state labels; Home, Rides and Profile share bottom navigation. Short entrance fades and upward shifts respect reduced-motion settings. The [adaptation note](../design/video-reference-adaptation.md) records the mapping. Root lint, typecheck, 9 Node checks, 73 rendered Router checks, Android JavaScript export and mobile-viewport browser previews passed. Native-device rendering remains unverified.

## 2026-11-24 — Phase 11 bounded foreground queue replay

Branch `task/p11-foreground-chat-sync` continues from multiple-draft commit `dfb5cb3`. [ADR-047](../01-architecture/architecture-decisions/ADR-047-foreground-chat-replay.md) replays the oldest encrypted Android chat draft while the conversation is open, foregrounded and freshly readable. Exact server-idempotent retries preserve local intent order; temporary failure backs off to at most two minutes, and current-access rejection stops automatic retries without deleting the draft. Cleanup uncertainty retries the same key. The rider can still retry or discard explicitly. No background service, native proof, WebSocket/FCM or completed-ride queue policy exists; T089/T090 remain in progress. Validation appears in the [branch index](review-branches.md).

## 2026-11-24 — Phase 11 multiple pending chat drafts

Branch `task/p11-multiple-pending-chat` continues from durable retry commit `0242035`. [ADR-046](../01-architecture/architecture-decisions/ADR-046-multiple-pending-chat-drafts.md) lets an Android rider compose further encrypted drafts while the oldest send is uncertain. The view shows the scoped pending count and oldest exact text; later drafts remain queued until the earlier key is confirmed and removed. A separate retry of each draft preserves local intent order, and discard affects only the oldest record. Expo Go retains the single in-memory path. Automatic reconnection replay, background delivery, native proof and retention remain open. See [branch evidence](review-branches.md).

## 2026-11-24 — Phase 11 durable Android chat retry

Branch `task/p11-durable-chat-retry` continues from encrypted queue commit `a3bc55c`. [ADR-045](../01-architecture/architecture-decisions/ADR-045-durable-chat-retry.md) connects the SQLCipher pending store to the rider chat view. On a supported Android development build, a draft is saved before its network send. An unconfirmed send survives component restart with its exact key, kind and text; retry reuses the server idempotency contract and removes the local row after a committed receipt. Storage failure blocks sends; pending drafts can be explicitly discarded. The current view handles one pending draft at a time with rider-driven retry. Automatic replay, multi-message offline composition, retention policy and native device proof remain open, so T089 is in progress. Validation is recorded in the [branch index](review-branches.md).

## 2026-11-30 — Authentication request limits

Branch `task/p5-mongodb-auth-rate-limits` adds atomic MongoDB fixed-window counters for development registration, login and OTP verification. The server permits at most 30 auth attempts per observed socket address in five minutes and 10 password attempts per normalized username in 15 minutes. It ignores forwarded address headers, stores counter keys as hashes and returns a safe 429 when a limit is reached. The app shows a fixed wait message. Local checks passed 74 backend cases, 142 actual Mongo/PostGIS/Redis integration cases, both production image modes, root lint/typecheck, 9 Node app checks and 73 rendered Router checks. This is partial T046 security evidence; production abuse policy, delivered OTP, account recovery and native proof remain open.

## 2026-11-30 — MongoDB account authentication correction

Branch `task/p5-mongodb-account-auth` replaces the Clerk runtime dependency and phone login with name, username, password and fixed six-digit test OTP `222222`. MongoDB holds account credentials, pending challenges and revocable sessions. PostgreSQL/PostGIS retains the mapped app account and all community, ride and location data. Native sessions use SecureStore, and web sessions use tab session storage. The backend disables this fixed-code flow in production and requires explicit development/test configuration. New Mongo accounts do not automatically inherit older Clerk-linked PostgreSQL accounts. Local verification passed 74 backend checks, 141 real disposable Mongo/PostGIS/Redis integration cases, both production image modes, root lint/typecheck, 9 Node app checks, 72 rendered Router checks and Android/web exports. Physical device proof remains open. See [authentication setup](../authentication.md) and [backend boundary](../authentication-backend.md).

## 2026-11-24 — Phase 11 encrypted pending chat storage

Branch `task/p11-encrypted-chat-queue-core` continues from rider receipt commit `7d352f9`. [ADR-044](../01-architecture/architecture-decisions/ADR-044-encrypted-chat-queue-core.md) introduces a separate Android SQLCipher database keyed through device-only SecureStore. Exact request key, kind, text and creation time are scoped to rider identity, community and ride; exact retries are idempotent, conflicting reuse fails, and a 100-row per-ride bound prevents unbounded pending data. A runtime SQLCipher check refuses Expo Go or an unencrypted build. This is storage only; app enqueue/replay, native proof and reviewed retention remain open. T089 remains in progress. See [branch evidence](review-branches.md).

## 2026-11-24 — Phase 11 rider chat receipt flow

Branch `task/p11-rider-receipt-flow` continues from receipt API commit `bd43abd`. [ADR-043](../01-architecture/architecture-decisions/ADR-043-rider-chat-receipt-flow.md), the [HTTP contract](../03-api/development-ride-chat.md) and OpenAPI0.14 add a server-derived viewer relation to each message. The rider view acknowledges delivered only for targeted messages received while its chat is open and foregrounded. The rider explicitly marks displayed targeted messages as read; late joiners can view earlier history without becoming original recipients. A sender can request aggregate counts per own message. The interface uses “acknowledged” wording and does not claim human attention. Durable offline queue, event/push delivery, production identity and native device evidence remain open. Validation is in the [branch index](review-branches.md).

## 2026-11-24 — Phase 11 development receipt HTTP contract

Branch `task/p11-chat-receipt-api` continues from recipient-core commit `5d98325`. [ADR-042](../01-architecture/architecture-decisions/ADR-042-development-chat-receipt-api.md), the [HTTP contract](../03-api/development-ride-chat.md) and OpenAPI0.13 expose strict POST acknowledgements to a currently joined targeted recipient and a sender-only GET of aggregate counts. Unknown or untargeted IDs cannot be acknowledged, mixed batches are atomic, and no actor selector is accepted. The routes use no-store responses and are disabled with the development identity boundary in production. The app does not yet call either route, so T087 remains in progress. See [branch evidence](review-branches.md) for local checks.

## 2026-11-24 — Phase 11 internal recipient receipt ledger

Branch `task/p11-chat-receipt-core` continues from Leader announcement commit `ac04ce3`. [ADR-041](../01-architecture/architecture-decisions/ADR-041-internal-chat-recipient-receipts.md) and the [database contract](../02-database/ride-chat-core.md) define a send-time snapshot of current intended recipients. Each recipient's delivered/read timestamps advance only after an explicit, authorized internal acknowledgement; page fetches and server storage alone do not advance them. Read also marks delivered, retries preserve timestamps, and a batch with any untargeted message rolls back. A current sender can request counts for an own message. Existing messages have no historical recipient snapshot. No HTTP acknowledgement route or app status display exists in this increment, so T087 remains in progress. Validation and limits are recorded in the [branch index](review-branches.md).

## 2026-11-24 — Phase 11 Leader announcement records

Branch `task/p11-leader-announcements` continues from `task/p11-text-message-api`. [ADR-040](../01-architecture/architecture-decisions/ADR-040-leader-ride-announcements.md), the [HTTP contract](../03-api/development-ride-chat.md) and OpenAPI0.12 add a Leader-only announcement POST under the default-off development identity boundary. The currently joined Leader's role is checked inside the write transaction; Co-leaders and Members are denied. Announcement receipts carry `kind: announcement` in the same ordered ledger. Exact key, text and kind retries return the original receipt; changing the text or crossing from announcement to ordinary text conflicts. Existing messages migrate to `kind: text`, and a populated announcement blocks kind-erasing downgrade. The rider view labels announcements and offers a separate Leader action; backend role checks remain authoritative. Delivery/read receipts, push, durable offline synchronization, production identity and device evidence remain open. Local and hosted validation status is recorded in the [branch index](review-branches.md).

## 2026-11-11 — migration readiness

On 2026-11-11, branch `task/p4-migration-readiness` extended backend readiness to require every local migration name to appear in PostgreSQL's migration history. The backend unit tests and Docker integration tests cover healthy dependencies, missing migration history, pending migrations, missing PostGIS, and unavailable Redis. This checks recorded names, not migration contents or product behavior. The live Google Drive tracker was not accessible from this environment; this repository record is the current local progress update.

## 2026-11-13 — truthful home shell

Branch `task/p3-honest-home-shell` starts at `c7fd364` because fetched `main` remains at `f571eb8` and none of the phase branches are merged into it. No main reconciliation was needed. This environment had no checkout; a fresh HTTPS clone was required.

The signed-in home now uses the approved light-theme colors, spacing and type scale, scrolls for smaller screens and enlarged text, and explicitly states that rides and tracking are unavailable. Fictional ride/map content and nonfunctional navigation labels were removed. No location permission or tracking was introduced. Inter loading and the approved mark remain a subsequent task.

Evidence: verified Node 26.13.0 download checksum; `npm ci`, `npm run check` (lint, typecheck, 16 tests) passed. No live Clerk session or Android device is configured here, so authenticated rendering, TalkBack and large-text checks remain unverified. Drive reads succeeded; tracker reconciliation is pending. Status: in review, not phase acceptance.

`npm run bundle:android` also passed (1,475 modules); this is a JavaScript/assets export, not an APK or device proof.


## 2026-11-13 — brand and typography integration

Branch `task/p3-brand-integration` stacks on `task/p3-honest-home-shell`. The app renders the checked-in helmet-and-road SVG with Expo Image and bundles six Inter weights through `@expo-google-fonts/inter` and Expo Font. Font loading gates navigation, with explicit startup loading/error states. Authentication typography, home tokens, sign-out feedback and startup typography use the bundled families. App configuration requests light mode. Authentication colors/layout and reusable controls still need P3 work.

SDK 58 index, Font, Image, and app-config documentation were fetched before API changes. `npm run check` passed lint, typecheck and all 16 existing tests under Node 26.13.0. Those tests cover mocked authentication and token contrast, not rendered font/image behavior. No device or live Clerk key is configured. Android font rendering, SVG appearance, offline font startup, TalkBack, dynamic text and live session validation remain open. Status: in review; no phase accepted.

Final Android export passed (1,488 modules) and includes the SVG plus exactly six Inter font assets. Imports target individual font files to avoid bundling unused weights. This does not prove device rendering or a live session. Next independent task: reusable authentication controls and the remaining token/accessibility pass; device validation needs an Android device and configured development identity.

## 2026-11-13 — shared authentication buttons

Branch `task/p3-auth-buttons` stacks on `task/p3-brand-integration`. A reusable primary/text button now serves send OTP, verify OTP and sign-out, with visible loading labels, busy/disabled accessibility states, a minimum 48-point target and flexible text height. Existing request guards and Clerk authorization remain in their callers. The authentication form's base text, surface, border, error and placeholder colors now use approved theme tokens. Full component coverage, navigation and device accessibility remain unfinished.

`npm run check` passed lint, typecheck and 16 existing tests on Node 26.13.0. The mocked tests do not establish UI rendering or live authentication. No backend code changed; historical backend and integration results have not been rerun for these UI-only tasks. No Android device/Clerk configuration is available. Next: input components and representative-screen accessibility checks. The Drive tracker's Detailed Tasks notes O28/O30 were updated and read back for the preceding two branches; phase statuses were not marked approved or complete.

`npm run bundle:android` passed for the shared-button branch (1,489 modules); no APK or device behavior was verified.

## 2026-11-13 — shared authentication fields

Branch `task/p3-auth-fields` stacks on `task/p3-auth-buttons` (`e8b7749`). A fresh fetch found no phase branch merged into `main`, and the working tree was clean before starting. SDK 58 docs/index and React Native TextInput documentation were fetched before changes.

A reusable `TextField` now serves country code, phone and OTP inputs. It supplies persistent phone-field labels, shared Inter/tokens, visible focus and disabled states, optional field-specific errors, and native input refs/callbacks. The existing phone normalization, OTP paste/focus/backspace handling and request guards remain in the screen. OTP inputs use two rows of three to retain 48-point minimum targets at 320px. Request errors remain form-level alerts rather than treating network failures as invalid input.

Verification under Node 26.13.0: `npm run check` passed lint, typecheck and all 16 existing tests. An isolated Expo Web fixture rendered the actual authentication screen with mocked Clerk resources (no SMS/session): Chromium/Playwright checked phone values/labels/focus, disabled editing during a pending request, six-digit paste and ref focus, empty-digit backspace, verification gating, 320px OTP targets/no horizontal overflow, return-to-phone value preservation, validation alerts and absence of browser runtime errors. Screenshots were inspected. The temporary harness is `/tmp/groupify-field-preview` in this environment; it is not a live-authentication test or a committed CI suite.

Device/autofill, native keyboard, TalkBack, large-text and live authentication remain unverified: no Android device or development Clerk configuration is available. Status: in review; P3 is not accepted or complete. Next: representative-screen accessibility (including enlarged text), then the remaining shell/state components whose dependencies are ready.

Final `npm run bundle:android` passed (1,490 modules); this is a JavaScript/assets export, not an APK or native device proof. No backend files changed or backend results claimed for this task.


## 2026-11-13 — authentication accessibility and large-text layout

Branch `task/p3-auth-accessibility` stacks on `task/p3-auth-fields` (`a6006f1`). A fresh fetch found main unchanged and the preceding branches still unmerged. SDK 58 index and React Native ScrollView/accessibility docs were fetched before changes.

At 320×568 with browser text sizes/line heights doubled, the original onboarding heading began 141px above the viewport and could not be scrolled into view. Onboarding now uses a ScrollView, a content-sized shared start button and a wrapping login label. False three-page pagination is removed, headings have header roles, and the decorative road image is excluded from accessibility. The dark brand-image overlay is stronger to improve text readability. Phone fields now stack so longer labels and enlarged values fit. The back and mode-switch controls have minimum 48-point targets and explicit disabled states. Resend uses the shared button with a readable countdown and disabled semantics; authorization and OTP request behavior remain unchanged.

Evidence: `npm run check` passed lint/typecheck and all 16 existing tests under Node 26.13.0. An isolated Expo Web fixture using the actual auth screen and mocked Clerk passed Chromium/Playwright checks at 320×568 with normal and simulated 2× text: heading reachable by scrolling, false pagination absent, start/login/back/phone/OTP/resend/verify controls reachable with minimum 48px targets and no horizontal overflow, country value fits, countdown disabled, and verification failure alert visible. Screenshots were inspected. The previous phone/OTP interaction smoke also passed. Scripts are `/tmp/groupify-field-preview/a11y-smoke.cjs` and `smoke.cjs` in this environment, not committed CI tests. No SMS was sent or live session established.

These browser checks scale computed font sizes and line heights; they do not prove Android font scaling, native keyboard/autofill, TalkBack announcements or focus order. Those checks remain blocked by the missing physical Android device and development Clerk configuration. Status: in review; no phase accepted. Next: reusable state treatments for startup/home, followed by device accessibility validation when available.

`npm run bundle:android` passed (1,490 modules). This is a JavaScript/assets export, not an APK or Android device validation. No backend code changed or backend test results claimed.

## 2026-11-13 — shared startup and home states

Branch `task/p3-startup-home-states` stacks on `task/p3-auth-accessibility` (`526eddb`). Fetch confirmed main unchanged and the prior stack unmerged; the checkout was clean before changes. SDK 58 index/safe-area documentation and React Native accessibility documentation were fetched before API work.

`StateNotice` and scrollable, safe-area-aware `StateScreen` now serve font loading/error, missing sign-in configuration, session loading, required account setup and home information. Startup provides SafeAreaProvider even before fonts load; pre-font/failure notices use system fonts. A missing Clerk key displays a readable configuration-unavailable state without mounting Clerk instead of throwing at module load. Pending account setup retains sign-out. Home explicitly describes features as unavailable; no empty server result or offline status is inferred. Buttons and loading notices use supported busy/disabled ARIA aliases after browser testing exposed that accessibilityState.busy was not emitted by the installed React Native Web version.

Node 26.13.0: `npm run check` passed lint, typecheck and all 16 existing tests. `/tmp/groupify-state-preview/smoke.cjs` exercises actual root/home components in an isolated Expo Web fixture. Chromium checks passed missing-key, font-loading/failure (system-font text and no Clerk mount), session loading, pending/current-task setup, mocked signed-in/out route selection and truthful home notices. Tests checked headings/error alerts, doubled-text scrolling at 320×568, sign-out failure/retry and busy/disabled button semantics. Screenshots were inspected. Clerk, router and font failures were mocked; a noncredential fixture marker enabled configured branches. No SMS, real key or live session was used. This temporary harness is not a committed CI suite and does not verify actual Expo Router navigation.

Physical-device safe areas, font scaling, TalkBack, native session behavior and live authentication remain unverified without an Android device and configured development identity. Offline detection, product empty-data states and synchronization await their actual data sources. Status: in review; no phase accepted. Next: verify actual protected navigation behavior with a persistent test harness, then device validation and remaining P3 components as dependencies allow.

Final `npm run bundle:android` passed (1,492 modules). This is a JavaScript/assets export, not an APK or physical-device proof. No backend code changed or backend test evidence claimed.

## 2026-11-13 — persistent protected-navigation tests

Branch `task/p3-protected-navigation-tests` stacks on `task/p3-startup-home-states` (`f08563b`). Fetch found main unchanged and the earlier stack unmerged. SDK 58 Router-testing and Jest documentation were fetched before setup. The SDK-compatible Jest/Expo preset and React Native Testing Library 14 are development dependencies; no existing locked package versions changed.

Eight committed integration tests now exercise the actual `src/app` root/screens through Expo Router's testing library. Router, Stack.Protected and route history are real; identity, token storage, font loading and native safe-area measurements are mocked. Coverage includes signed-out home deep links, signed-in entry from both routes, authentication/session-loss history updates, session loading, pending/current-task setup, and sign-out busy/duplicate/failure/retry behavior. Tests and mocks are outside app routes. `npm test` now runs both the Node suite and navigation suite; existing CI invokes it through `npm run check`. Typecheck includes the navigation fixtures. See [the suite guide](../../tests/navigation/README.md).

The eight tests passed. A temporary negative control bypassed the home guard: the signed-out deep-link test correctly failed with expected `/` versus received `/home`. The original guard was restored immediately; no production source change is part of this task. This proves the test detects a protection regression rather than relying on a mocked router. No live Clerk session or SMS was used. Device/native navigation, session persistence, TalkBack and backend authorization remain unverified without the relevant environment and physical device. Status: in review, not phase acceptance. Next: extend persistent coverage to the phone/OTP UI and startup failures; live/device checks remain blocked by missing development identity/device.

Final evidence on Node 26.13.0 after `npm ci`: `npm run check` passed lint/typecheck, 16 Node tests and eight Router tests. `npm run bundle:android` passed (1,492 modules); its Hermes filename remains `entry-1737717aec862ecf8df76d89df3ccab5.hbc`, matching the preceding task's export. This is not an APK/device or live-authentication proof. Existing CI will run the expanded check command; a hosted run has not been verified here. No backend code changed or backend tests claimed for this task.


## 2026-11-13 — persistent phone/OTP and startup tests

Branch `task/p3-auth-interaction-tests` stacks on `task/p3-protected-navigation-tests` (`31ba96e`). Fetch found main unchanged and the preceding stack unmerged; the checkout started clean. The SDK 58 index and Router-testing documentation were fetched before test changes. No runtime dependencies or production source changed.

The committed Clerk fixture now supplies controllable phone create/send/verify/finalize responses and records provider mounts. Thirteen new phone UI tests exercise the actual screen through the real Router: invalid phone input, sign-in/sign-up normalization and successful activation, pending-send disabled editing/duplicate prevention, send/verify failure and retry, pasted-code editing/incomplete-code gating, resend cooldown/reset, back-to-phone preservation, incomplete verification and finalization failure. Three startup tests verify font loading/error and missing-key states without mounting Clerk. Phone numbers/codes are fictional fixtures; no SMS, real credentials or live session are used. Fake clocks advance cooldowns without changing the production delay. See [the integration-test guide](../../tests/navigation/README.md).

`npm run check` passed lint, typecheck, 16 Node tests and 24 integration tests (40 total) under Node 26.13.0. `npm run bundle:android` passed (1,492 modules); the Hermes filename remains `entry-1737717aec862ecf8df76d89df3ccab5.hbc`. Existing CI includes these tests through the unchanged check command; a hosted run has not been verified here. No backend changes/tests are claimed. This is JavaScript integration/bundle evidence, not an APK, SMS delivery, a live session, keyboard/autofill, native focus, TalkBack or device validation.

Status: in review, not phase acceptance. Live/device checks remain blocked by missing configured development identity and physical Android device. Next independent implementation task: P4 API conventions/error model. It can proceed without product-schema, profile-visibility, recovery or production-provider decisions; those remain explicitly open.


## 2026-11-13 — HTTP error conventions and request correlation

Branch `task/p4-api-error-conventions` stacks on `task/p3-auth-interaction-tests` (`c7649de`). A fresh fetch found main unchanged and the earlier stack unmerged. Nest middleware/exception-filter documentation and installed Nest 12 adapter behavior were checked before implementation.

Global HTTP middleware/filter now provide server-generated UUID request IDs and `{statusCode, code, message, requestId}` error bodies with matching headers and no-store caching. Public messages come from a fixed allowlist rather than exception/request content. Server-error logs contain only event/ID/status/code and logging metadata. Malformed JSON before route middleware also gets an ID. Health success bodies and readiness conditions remain unchanged; readiness failures now use the new envelope. This compatibility change and remaining versioning/validation/idempotency/authentication decisions are documented in [API conventions](../03-api/api-conventions.md). No product schemas, access grants or provider choices were introduced.

Node 26.13.0: backend `npm ci` and `npm test` passed TypeScript build plus 11 loopback HTTP/health checks. Tests cover common/fallback/invalid statuses, unknown/root/wrong-method routes, caller-ID replacement, unchanged success, malformed/oversized JSON, and absence of synthetic sensitive markers in error bodies and captured error logs. Root `npm run check` passed lint/typecheck, 16 Node and 24 integration tests (40 app tests). No mobile runtime code changed; no APK/device/live-authentication result is claimed.

**Integration blocker:** `npm run test:integration:docker` was attempted against the managed local daemon. It failed before tests while extracting the PostGIS image with `failed to register layer ... no space left on device`. The daemon reports VFS storage at `/home/dockerd/.local/share/docker`; that path is inaccessible to this UID 1000 process. The workspace filesystem still reported 4.4 GB free and free inodes, so workspace free space does not establish daemon storage capacity. The test created no running containers; no unrelated images/volumes were pruned and Docker storage configuration was not changed. Real PostGIS/Redis/migration checks therefore did not run for this task; prior results are historical only.

Status: in review; no phase accepted or complete. Next independent task: machine-readable health/error API contract. Rerun Docker dependency/migration integration after managed-daemon storage is repaired. Live Clerk/device evidence and product/provider/recovery decisions remain open.


## 2026-11-13 — machine-readable health/error contract

Branch `task/p4-openapi-health-contract` stacks on `task/p4-api-error-conventions` (`799cead`). Fetch confirmed main unchanged and the preceding stack unmerged. OpenAPI 3.0.3 was used as a reversible technical convention for the implemented foundation only.

The [OpenAPI document](../03-api/openapi.json) describes only public GET liveness/readiness, strict success/error schemas, required server UUID headers and no-store errors. No product route, security scheme, deployment URL, Swagger runtime endpoint or authorization policy is introduced. Swagger Parser (external reference resolution disabled), Ajv and standard formats are development dependencies. A shared checker validates live response bodies/headers and status/ID correlation. The focused suite covers document validity, real HTTP liveness, controlled readiness success/failure, shared unknown-route errors, and negative cases for payload/header/correlation drift. The existing HTTP-error and real dependency integration suites also use the checker. All new code is test/documentation code; runtime source is unchanged.

Node 26.13.0: backend `npm test` passed TypeScript build and 16 checks. Root `npm run check` passed lint/typecheck, 16 Node and 24 integration tests (40 app tests). Focused readiness success/failure is deliberately stubbed at the service boundary; it is not PostGIS/Redis evidence. The preceding managed Docker image-extraction storage blocker remains unresolved, so the real dependency/migration suite was not rerun or claimed as passing. No device/APK/live-authentication proof is claimed. Existing CI includes the checks via backend `npm test`; a hosted run has not been verified here.

Status: in review, not phase acceptance. Next independent task: development identity-verification foundation that fails closed without trusted configuration and grants no product access. Account mapping/status, profiles, recovery, production provider/SMS, deployment and physical-device decisions/evidence remain open. Real dependency integration must be rerun after managed Docker storage is repaired.

A fresh backend `npm ci` and `npm run test:contract` also passed (five focused checks). Final lint/typecheck passed. No previously locked package versions changed; only development validator dependencies were added. The contract is checked in and tested, not exposed as a deployed service.


## 2026-11-13 — development external-identity verification foundation

Branch `task/p5-development-identity-verification` stacks on `task/p4-openapi-health-contract` (`49d131f`). Fetch found main unchanged and the earlier stack unmerged. [ADR-018](../01-architecture/architecture-decisions/ADR-018-development-identity-verification.md) records this bounded technical direction for review. Clerk remains approved for development only; no product schema or authorization policy is selected.

`IdentityModule` exports an opt-in, non-production-only `DevelopmentIdentityService` using pinned `@clerk/backend` 3.28.0 `authenticateRequest()`. It requires explicit trusted issuer/audience/authorized-party configuration and a pinned RSA public key, rejects pending/malformed/expired/wrong-signature/unsupported claims and actor tokens, and returns only immutable external provider/subject/session metadata. It accepts no cookies, refresh or handshake outcome, performs no JWKS lookup, and disables SDK telemetry. Missing/invalid configuration and production mode fail closed. It adds no public controller or global product-access guard; health remains public. No account status, membership, role or tracking-consent grant follows verification.

**SDK constraint:** installed 3.28.0 requires a backend secret even with `jwtKey`, contrary to the fetched documentation's either/or wording. Runtime configuration now explicitly requires a server-only development secret; the SDK check was not bypassed or patched. Local tests use an obvious noncredential marker plus ephemeral RSA keys/tokens in memory. No real provider secret/token was supplied or saved. See [configuration, strict token profile and limits](../authentication-backend.md). Actual native token audience/party/status compatibility and key pairing have not been verified, and the client/token template was not altered.

Node 26.13.0: fresh backend `npm ci` and `npm test` passed TypeScript build and 28 checks, including 12 new identity checks against the real SDK. Coverage includes claim/signature/time/configuration failures, pending/unknown state, key replacement, safe 401/503 HTTP presentation, disabled public liveness, and no outbound fetch or console output. Keys/tokens stay in memory. Root `npm run check` passed lint/typecheck plus 40 app tests. No existing locked package versions changed. No APK/device/live session is claimed. The previously recorded managed Docker PostGIS extraction/storage blocker is unresolved; real dependency/migration tests were not rerun or claimed as passing.

Status: in review, not phase acceptance. Live verification is blocked by absent configured development identity/keys and unconfirmed native token claims. Provider revocation and Groupify deactivation are not detected by networkless signature checks; account mapping/current-status authorization must precede any product access. Next: prepare a concrete account/profile/lifecycle contract for owner review while keeping recovery, visibility, legal-retention handling and production-provider decisions explicit. Physical Android evidence remains unavailable without a device.


## 2026-11-13 — concrete account/profile/lifecycle review contract

Branch `task/p5-account-profile-contract` stacks on `task/p5-development-identity-verification` (`3a4e1bc`). Fetch confirmed main unchanged and the prior stack unmerged; the checkout started clean. This task changes documentation only, not runtime behavior, migrations, dependencies or permissions.

The [concrete contract](../02-database/account-profile-contract.md), [ADR-019](../01-architecture/architecture-decisions/ADR-019-account-profile-lifecycle-contract.md) and separate [draft OpenAPI](../03-api/account-profile.draft.openapi.json) specify candidate account/link/profile fields and constraints, exact identity uniqueness, self-service endpoint semantics, version preconditions, idempotency/proof replay ordering, a proposed fixed 720-hour recovery clock and purge/recovery race rules. Erasure inventories explicitly distinguish shared records, media, providers and backups; account recovery/deletion cannot restart or extend detailed-location retention. The draft is marked proposed/unimplemented, and its paths are separate from the implemented health API.

Owner review items R1–R4 remain unresolved: self/inactive profile access and shape/picture policy; fresh action-bound deletion/recovery proof and lost-phone handling; exact clock/boundary/concurrency semantics; and media/shared-record/provider/legal/backup/identity-reuse handling. Proposed validation bounds are not approved product requirements. There is no new cross-user lookup, leader-editing grant, automatic login recovery, schema migration or erasure job. Publishing the draft does not accept a phase or satisfy the approved profile/deletion requirements.

Verification under Node 26.13.0: draft OpenAPI 3.0.3 validates with external references disabled, all component schemas compile with Ajv, proposed paths do not overlap the implemented contract, and changed-file Markdown link targets exist. Root `npm run check` passed lint/typecheck and 40 app tests; backend `npm test` passed build and 28 checks. These validate existing code and document structure, not implemented lifecycle behavior, SQL migrations, real recovery, media deletion or policy acceptance. Real PostGIS/Redis/migration checks remain blocked by the previously recorded managed Docker storage failure and were not rerun. Live Clerk/native token configuration and physical-device evidence remain unavailable.

Status: review draft ready; profile/recovery implementation remains unstarted pending the relevant decisions. Next: review R1–R4 before dependent P5 migrations/APIs; independent P4 module-boundary consolidation can proceed without deciding those permissions or lifecycle policies. No phase marked approved/complete.

## 2026-11-13 — P4 backend module boundaries

Branch `task/p4-backend-module-boundaries` stacks on `task/p5-account-profile-contract` (`967b921`). Fetch found main unchanged and the preceding stack unmerged; the checkout started clean. Nest module documentation was checked before refactoring.

`AppModule` now composes `HttpInfrastructureModule`, `HealthModule` and `IdentityModule`. HTTP infrastructure owns global safe error formatting and request-ID middleware; health owns its controller/private readiness service. Development identity retains its explicit verifier export with no product grant. No provider is duplicated in the root, and no empty product modules were added. Health service/controller file locations and contents are unchanged, preserving the existing compiled migration lookup and readiness behavior. See [module ownership](../01-architecture/backend-modules.md).

Node 26.13.0: backend `npm test` passed TypeScript build and all 28 checks, including cross-module error/request-ID handling, health/OpenAPI responses and disabled development identity. Root `npm run check` passed lint/typecheck and 40 app tests. No dependencies, migrations, API contract, credentials, account permissions or lifecycle policies changed. The existing Docker PostGIS extraction/storage blocker remains unresolved; actual dependency/migration integration was not rerun or claimed as passing. No live Clerk/device evidence is claimed.

Status: in review, not phase acceptance. P5 account/profile/lifecycle implementation still depends on the concrete R1–R4 decisions; this refactor does not approve them. Next independent work: assess the remaining P1 provider/device evidence and P4 operational gaps against the tracker while the contract is reviewed; live identity/device and Docker blockers remain explicit.

## 2026-11-14 — P1/P4 gap review and process lifecycle proof

Branch `task/p4-process-lifecycle-checks` stacks on `task/p4-backend-module-boundaries` (`ae4e13b`). The checkout started clean and fetch found main unchanged. The [gap review](../01-architecture/foundation-gap-review.md) separates implemented foundation evidence from remaining provider, device, authorization and operational decisions.

Main now reports fixed structured startup-failure reasons, closes an app after listen failure, and uses the existing Nest shutdown hooks. HTTP infrastructure records `http_shutdown_complete` after HTTP disposal. Four committed tests run actual `dist/main.js` child processes for health startup, unavailable readiness, invalid/busy ports and SIGTERM with an acknowledged unfinished request. Test-owned children/sockets are cleaned on failure. A temporary negative control removed shutdown hooks and made the in-flight drain check fail; source was restored before full verification. No provider, access policy, API payload, migration or production shutdown deadline changed.

Node 26.13.0: backend `npm test` passed build and 32 checks; root `npm run check` passed lint/typecheck and 40 app tests. No dependency or lockfile changes. The process checks use isolated application configuration and loopback requests; they do not establish persistent-job/DB/WebSocket/media draining, SIGKILL recovery, production hosting or device behavior.

**New hosted evidence:** Actions run 43486975525 at exact parent commit `ae4e13bb6838cc43241583f3108dab026e69a020` succeeded; its verify job reports app/backend checks, real PostGIS/Redis integration and Android-JS bundling successful. This improves on the earlier "hosted run unverified" snapshots for the parent only. The managed local Docker storage blocker is not repaired; no new local integration pass is claimed. Current implementation commit `7aaf58878c1c6ec6089a69a9a2ea717c214fc219` also passed [Actions run 43541591598](https://github.com/mdzunayed/groupify/actions/runs/43541591598): app/backend checks, real PostGIS/Redis integration and Android JavaScript bundling. This evidence does not repair local Docker or establish native/device/live-provider behavior.

Status: in review, not phase acceptance. P1 external providers/quotes and physical-device proofs remain open; P5 R1–R4 decisions and real development identity/native claims are still required before dependent implementation. Next: provider-session revocation verification can proceed independently of account/profile policy; the current networkless JWT verifier cannot detect it. Preserve Groupify account/status/role/consent authorization as a separate unimplemented boundary.

## 2026-11-14 — current development provider-session status

Branch `task/p5-provider-session-status` stacks on `task/p4-process-lifecycle-checks` (`4b08e4d`). Fetch confirmed main unchanged and the preceding stack unmerged; the checkout started clean. Clerk's supported session-read documentation, versioned 2026-05-12 BAPI schema and installed 3.28.0 SDK were inspected before implementation. [ADR-020](../01-architecture/architecture-decisions/ADR-020-development-session-status.md) records the bounded development choice and [configuration/evidence](../authentication-backend.md) describes the actual behavior.

After existing local signature/issuer/audience/party/time/active-token checks, verification reads the current provider session using the server-only development secret. It requires matching ID/subject, active status, no actor and future millisecond expiry/abandonment. JWT expiry is checked again after the request. Missing/non-active/mismatched sessions return safe 401; provider credentials/rate limits/network/abort/parse failures return safe 503. No cached status or offline acceptance is used. A fixed HTTPS REST read is used because the SDK's getSession has no cancellation option; native fetch uses a 2,500ms request/body abort deadline, rejected redirects and no-store caching. This is a reversible development request deadline, not a production SLA or PTT timeout. There are no provider writes, notifications, refresh or key-fetch fallbacks.

Node 26.13.0: backend `npm test` passed TypeScript build and 37 checks, including 17 identity checks; root `npm run check` passed lint/typecheck and 40 app tests. Local RSA keys/tokens are ephemeral; all provider responses/errors are mocked, with no real provider request or credential. Invalid local credentials must make zero provider calls. Tests cover repeated status checks for the same valid JWT, revoked/missing/expired/mismatched sessions, actor rejection, safe HTTP 401/503, credentials/limits/network/JSON failures, cancellation options and bearer expiry during lookup. A temporary negative control bypassed the status read and made the revocation test fail; source was restored before the full passing suite. No dependencies/lockfiles, public endpoint, API payload, schema or account permissions changed.

Live Clerk/native compatibility, actual provider revocation/consistency/latency/quota and physical Android behavior remain unverified without development environment configuration and a device. A provider response is a point-in-time observation; no atomic or zero-delay revocation guarantee is claimed. Groupify account mapping/current-status authorization, profile visibility and recovery/deletion R1–R4 remain unimplemented/unresolved. Local Docker storage is still blocked; real dependency integration for this branch awaits hosted CI after push. Prior hosted lifecycle evidence applies to its recorded implementation commit only.

Status: in review, not phase acceptance. Drive T042 retains the earlier verifier history and records this extension separately. Next: inspect this branch's hosted checks; verify real development native-token/session behavior when configured, and resolve the concrete account/profile contract dependencies before product access. Providers, production SMS/hosting/maps/PTT and physical-device proofs remain open.

## 2026-11-14 — internal account mapping and status transaction

Branch `task/p5-account-authorization-foundation` stacks on `task/p5-provider-session-status` (`d2791c7`). Fetch succeeded in this turn with the existing authentication; main remains unchanged and the preceding stack unmerged. The earlier shell-authentication failure is therefore a historical limitation, not a current push result. PostgreSQL 16 row-lock and node-postgres transaction documentation were checked. [ADR-021](../01-architecture/architecture-decisions/ADR-021-account-authorization-transaction.md) and the [implemented boundary](../02-database/account-authorization-foundation.md) distinguish this narrow infrastructure increment from the unaccepted full profile/lifecycle draft.

A transactional migration adds generated account IDs, active/deactivated access state and exact unique provider/issuer/subject links with restricted FKs. There is no profile, phone/OTP/token storage, implicit registration, public account endpoint, recovery clock, erasure worker or role/ride/consent grant. Populated downgrade is refused under exclusive table locks; empty disposable databases can roll back. Identity links remain personal data and no production retention/reuse policy is inferred.

AccountsModule exports an internal service which verifies the current development provider session before opening the database, then resolves the exact mapping and share-locks account/link rows throughout protected SQL. Missing/inactive mappings deny identically. The callback receives a frozen internal ID and must use its supplied client, leave transaction control to the service, avoid network work/external effects and complete its SQL before returning. Errors roll back; COMMIT returning ROLLBACK cannot become success. Connections close on completion/failure, errors/configuration are sanitized and there are no automatic retries. This does not terminate sockets/media or prove device invalidation, full lifecycle behavior or public product authorization.

Local Node 26.13.0: backend npm test passed TypeScript build and 40 checks; root npm run check passed lint/typecheck and 40 app tests. Ten committed real-PostgreSQL checks cover mapping/constraints, injection safety, state refresh, protected commit/rollback, swallowed SQL errors, database-observed row-lock contention and populated rollback refusal. They join the existing four health/dependency integration checks. Their execution awaits hosted CI after push because the managed local Docker PostGIS extraction/storage blocker remains unresolved and native PostgreSQL tools are absent. Do not count these newly written database checks as passing yet. No dependency/lockfile or public API contract changes.

Status: in review, not phase acceptance. The initial profile-access question and R1–R4 remain separate; this branch supplies no answer or public grant. Live Clerk/native configuration and Android device evidence remain unavailable. Next: inspect actual hosted migration/authorization results and fix any failures, then implement explicit internal account provisioning and duplicate-identity race handling without implicit login recovery or public profile access.


## 2026-11-14 — explicit internal account provisioning

Branch `task/p5-explicit-account-provisioning` stacks on `task/p5-account-authorization-foundation` (`603ef3b`). That exact parent passed hosted [run 43544483746](https://github.com/mdzunayed/groupify/actions/runs/43544483746): app/backend checks, all 14 real PostGIS/Redis integration cases and Android JavaScript bundling. This supersedes its then-pending CI snapshot, without claiming local Docker repair, live identity/device evidence or phase acceptance.

AccountsModule now exports a separate explicit internal AccountProvisioningService. It verifies the current provider session, resolves an existing active exact identity, or atomically creates a new account/link. Inactive mappings return safe 403 without reactivation or replacement. Concurrent unique-link conflicts remove the losing unlinked candidate in the same transaction, then lock/read the committed winner. The shared transaction/lookup helper now explicitly uses Read Committed so the follow-up select sees the winning commit. Failed link inserts roll back the candidate as well; commit must succeed before a frozen result is returned. The existing active-account guard uses the same helper and retains its status/lock/rollback checks.

There is no public bootstrap controller, login side effect, profile completeness/visibility decision, phone merge, new role grant, migration or provider write. The [implemented boundary](../02-database/account-authorization-foundation.md) and ADR-021 describe the extension. R1–R4 remain pending for their public profile/lifecycle/media/identity-reuse decisions; this method is not a purge/reuse policy and does not create real user accounts in this environment.

Node 26.13.0: backend npm test passed build and 42 checks; root npm run check passed lint/typecheck and 40 app tests. Six added real-database provisioning tests cover replay, concurrent convergence/no orphans, inactive refusal, namespace separation and failed-link rollback. One test holds a manually uncommitted winning link and requires four actual competing inserts to be observed waiting in PostgreSQL before committing it, forcing the conflict/cleanup path without mocking SQL. Together with the prior suite there are now 20 real dependency/authorization/provisioning integration cases; this branch's execution awaits hosted CI after push. Native PostgreSQL is absent and the managed Docker storage blocker remains, so no local integration pass is claimed. Provider identity is stubbed only at the database suite boundary; no live Clerk or Android behavior is established.

Status: in review, not phase acceptance. Next: inspect current hosted results and fix failures; then the approved community-creator/Leader invariant can be implemented as an internal transaction without choosing invitation, succession, profile visibility or public recovery policy. Live configuration/device proofs remain separate blockers.


## 2026-11-14 — internal community creation and initial Leader

Branch `task/p6-community-creation-core` stacks on `task/p5-explicit-account-provisioning` (`71721d2`). Fetch found main unchanged; no prior stack was merged. The exact parent passed [hosted run 43545283767](https://github.com/mdzunayed/groupify/actions/runs/43545283767), including all 20 real PostgreSQL/PostGIS/Redis integration checks, backend/app checks and Android JavaScript bundling. In particular, concurrent provisioning and forced uncommitted winner/loser cleanup now have real database evidence.

[ADR-022](../01-architecture/architecture-decisions/ADR-022-community-creation-transaction.md) and [creation scope](../02-database/community-creation-core.md) describe an internal service that uses current active-account authorization to atomically create a community and its verified creator's Leader membership. The schema stores independent communities and membership with exactly Leader/Co-leader/Member; restricted FKs and a guarded populated downgrade prevent accidental cascades/data loss. No caller-selected creator/role, public controller/UI, invitation, promotion/removal/succession, ride/location grant or paid/membership/population cap is added. Creation actor/time is recorded, but full membership-change audit history remains unimplemented. Creator/membership identifiers remain personal/shared records whose retention/erasure rules are not decided here.

Community names use NFC/trim, control rejection and a reversible development bound of 1–100 code points, with SQL character-length checks and parameterized storage. This is an engineering choice in review, not a settled product naming limit or membership cap. Public metadata/API policy and the account/profile/lifecycle dependencies remain open. No phase is accepted.

Node 26.13.0: backend npm test passed build and 42 checks; root npm run check passed lint/typecheck and 40 app tests. Eight new real-database tests cover atomic initial Leader membership, inactive refusal, Unicode/parameterization, invalid-name no-write behavior, independent communities, exact role vocabulary, forced membership-write rollback and populated downgrade refusal. Integration files now run serially because disposable-database orphan/rollback assertions require exclusive fixture observation. This gives 28 committed integration cases; this branch's actual execution awaits hosted CI after push. No dependency/lockfile, implemented public OpenAPI or Expo/native API change. Local Docker PostGIS storage remains blocked and native PostgreSQL is absent; no local integration/device/live-provider result is claimed.

Status: in review. Next: inspect hosted migration/community results and fix failures; then enforce the already-approved Leader/Co-leader management capability matrix under current membership row locks, without selecting later role-assignment, invitation or ride-lifecycle behavior. Profile access, R1–R4, live native/Clerk settings and physical-device proofs remain separate.


## 2026-11-14 — current-community management capabilities

Branch `task/p6-community-management-authorization` stacks on `task/p6-community-creation-core` (`69922ee`). Exact parent [run 43546013578](https://github.com/mdzunayed/groupify/actions/runs/43546013578) passed all 28 real database/integration checks, backend/app checks and Android JavaScript bundling. That validates the internal creation core at its recorded commit; it does not accept P6 or establish a public/live/device flow.

The internal CommunityAuthorizationService enforces only approved starter management grants: Leader for roles/membership, Leader and Co-leader for rides/invitations. It resolves the current verified active account's membership for the requested community and locks that membership through protected SQL in the same transaction. Missing membership/community, insufficient role and unrecognized runtime capabilities fail closed. Another community's role and creator metadata do not substitute for current membership. Canonical UUID validation and parameterized lookup return a frozen internal actor/resource/role context. Actual role assignment, invitations, membership mutations, audit history and precise ride/resource predicates remain separate; no public endpoint or chat/PTT/SOS/location capability is added. See [management scope](../02-database/community-management-authorization.md) and the ADR-022 extension.

Node 26.13.0: backend npm test passed TypeScript build and 42 checks; root npm run check passed lint/typecheck and 40 app tests. Six added real-PostgreSQL groups cover all three roles/four management capabilities, cross-community isolation, unknown/ride/location capability refusal, creator-without-membership/inactive refusal, UUID safety/canonicalization and database-observed row-lock contention during role revocation/removal. The combined committed integration count is now 34; this branch's real execution awaits hosted CI after push. No dependency/lockfile, migration, implemented public API or native API changes. Local Docker storage/native PostgreSQL limitations remain; no local integration/live-provider/device pass is claimed.

Status: in review, not phase acceptance or permission to invent unresolved grants. Next: inspect current hosted results; harden the existing strict bearer parser's terminal-whitespace boundary if a focused reproduction confirms the suspected JavaScript end-anchor edge case. Public profile/lifecycle and downstream product workflows remain subject to their existing consequential decisions and live/device evidence.


## 2026-11-14 — reject malformed Unicode community names

Branch `task/p6-unicode-community-names` stacks on `task/p6-community-management-authorization` (`2cbe622`). The exact parent passed [run 43546670446](https://github.com/mdzunayed/groupify/actions/runs/43546670446), including all 34 real database cases, backend/app checks and Android JavaScript bundling. That establishes current-community management/role-lock evidence at the recorded commit, without public mutator, live session/device or phase acceptance claims.

Investigation reproduced acceptance of an isolated UTF-16 surrogate by CommunityCreationService: the pre-fix isolated callback/UTF-8 round-trip harness recorded two write calls and changed the input to a replacement character. SQL responses were stubbed in that harness; the encoding round trip was real. Validation now rejects Unicode surrogate code points before community/membership SQL writes, alongside control characters. Valid supplementary characters still pass. The existing real-database invalid-name/no-write test now includes high/low isolated surrogates, alone and inside text, while the valid 100-emoji case remains. No product naming bound, schema, role, API or provider policy changed.

A separate suspected JavaScript bearer end-anchor issue was tested with terminal CR/LF/U+2028/U+2029 in signed bearer/session values. All cases were already rejected before provider lookup; that hypothesis was not reproduced, its temporary probe was removed and identity runtime is unchanged. No authentication vulnerability or fix is claimed.

Verification: the rebuilt isolated encoding reproduction rejects malformed names with safe 400 and zero write callbacks, and preserves a valid emoji. Node 26.13.0 full verification passed: backend TypeScript build and 42 checks; root lint/typecheck and 40 app tests. The updated 34-case integration suite awaits hosted CI after push; no new local database pass is claimed. Local Docker storage/native PostgreSQL and live Clerk/device limitations remain; the isolated harness is not actual PostgreSQL or live-provider evidence.

Status: in review, not phase acceptance. Next independent foundation work is the remaining P4 WebSocket transport/authentication boundary; public product/profile/lifecycle workflows still require their relevant policy, configuration and device evidence. No new chat/PTT/SOS/location or membership capability is inferred.

## 2026-11-14 — opt-in development WebSocket authorization boundary

Branch `task/p4-development-websocket-boundary` stacks on `task/p6-unicode-community-names` (`f22c8ce`). Fetch succeeded with main unchanged. Exact parent [run 43547550557](https://github.com/mdzunayed/groupify/actions/runs/43547550557) passed all 34 database cases, backend/app checks and Android JavaScript bundling, including the malformed-Unicode no-write regression and valid 100-emoji case. No local Docker repair or live/device proof follows.

[ADR-023](../01-architecture/architecture-decisions/ADR-023-development-websocket-boundary.md) and the [development protocol](../03-api/development-websocket.md) describe a private no-server ws adapter owned by RealtimeModule on Nest's existing HTTP server. It is absent unless explicitly enabled in development/test; production never installs it. Current provider verification and active-account SQL finish before upgrade and repeat for each supported diagnostic check. Only a fixed account-check event is accepted; packets contain no account/provider identity, role, room, ride, profile or location. Missing/inactive mappings never provision implicitly. Query/cookie/subprotocol credentials are not accepted. Safe HTTP upgrade errors share the existing formatter; request IDs are server-generated and raw data/errors are not logged or reflected.

Owned pending upgrades and connected peers terminate on shutdown. Development-only 8KiB decoder/one-in-flight bounds and disabled compression are documented engineering choices, not population/member limits or PTT duration timeouts. No app client, product message/broadcast, Redis fanout, persistence/replay, proactive idle-session invalidation, WSS/proxy/rate policy, provider/production choice, audio transport or location grant is implemented. Open sockets and native ping/pong are not an ongoing authorization cache. Exact future resource/action/participant/consent checks remain required.

Pinned backend dependencies add only ws 8.23.0 and development types 8.18.2; previous locked versions are unchanged. Source/versioned ws API and Nest adapter/guard docs were checked. No Expo/native dependency or API changed. Process-child tests explicitly disable the optional transport. Node 26.13.0: backend npm test passed build and 50 checks (eight actual-transport protocol tests with mocked account boundary); root npm run check passed lint/typecheck and 40 app tests. Four added PostgreSQL-backed WebSocket cases stub only upstream identity and exercise actual mapping/status transactions before upgrade/across frames, including deactivation/unlink and implicit-provision refusal. Together there are 38 committed integration cases; current-branch execution awaits hosted CI after push. Local Docker storage remains blocked and native PostgreSQL is absent, so no local database pass is claimed.

Status: in review, not phase acceptance. Actual Clerk/native configuration, physical Android/background proof and provider quotas/consistency remain unverified. Next: inspect hosted transport/database results and fix failures; then use the existing approved profile-management requirement and conservative self-only active-account development boundary for the next reversible text-profile increment, clearly retaining required picture support, recovery/erasure policy, cross-user visibility and owner phase acceptance as separate unfinished decisions. The earlier preference question is not treated as phase or privacy-policy acceptance.


## 2026-11-14 — explicit development account bootstrap HTTP API

Branch `task/p5-development-account-bootstrap-api` stacks on `task/p4-development-websocket-boundary` (`f0ddccf`). Fetch found main unchanged and the stack unmerged. Exact parent [run 43549327062](https://github.com/mdzunayed/groupify/actions/runs/43549327062) passed locked installs, 50 backend checks, all 38 real database/transport cases, app checks and Android JavaScript bundling. WebSocket status changes now have hosted evidence with upstream identity stubbed; no real provider/native/device/production proof is implied.

POST /v1/accounts/bootstrap exposes the already-tested explicit provisioning transaction through current development bearer/provider verification. Empty request/empty JSON only; queries, caller IDs/subjects/phones/roles and unsupported body types are rejected. After SQL commit it returns only the caller's generated account UUID with 201 new/200 existing, no-store/server request ID and no cookie/provider/profile/role data. Current inactive mapping remains 403 with no replacement/recovery or deadline change. Disabled/unconfigured/production verification remains 503. This is a conservative development registration implementation for review under the requested roadmap, not R1–R4 policy or phase acceptance, complete profile/OTP proof, public production availability or app integration.

[OpenAPI 0.2.0](../03-api/openapi.json) now describes health plus this protected POST, with operation-specific development bearer security; health stays public. [The guide](../03-api/development-account-bootstrap.md), module ownership, authentication notes and broader draft distinguish the actual narrow response from unaccepted profile/lifecycle candidates. No new dependency, lockfile, migration, root app or native API change.

Node 26.13.0: backend npm test passed TypeScript build and 55 checks; root npm run check passed lint/typecheck and 40 app tests. Five HTTP groups cover conditional status/strict response schema, header/body/query defenses, redaction, actual disabled/production verifier behavior and absence of listing/profile/lifecycle routes. Five new real-PostgreSQL HTTP cases stub only upstream identity for new/repeated/concurrent mapping, inactive refusal, invalid authentication and caller-input no-write checks. They bring committed integration count to 43; this branch's execution awaits hosted CI after push. Local Docker storage/native PostgreSQL remain unavailable, so no local database result is claimed. No actual user account/Clerk request or device session is created by tests.

Status: in review. Next: inspect hosted results, then implement the approved profile text attributes using a conservative active-self-only development boundary and document its field/visibility choices as in review. The earlier optional preference question is not phase/policy acceptance. Required picture support, other-rider visibility/edits, media ownership, lifecycle R1–R4, production identity/SMS, actual native claims and physical-device evidence remain separate unfinished work. No blanket legal/location-retention extension or implicit login recovery is introduced.


## 2026-11-14 — active-self development profile text API

Branch `task/p5-self-profile-text-api` stacks on `task/p5-development-account-bootstrap-api` (`fecff39`). Exact parent [run 43550744719](https://github.com/mdzunayed/groupify/actions/runs/43550744719) passed 55 backend checks, all 43 real database/transport/HTTP integration cases, app checks and Android JavaScript bundling. Development bootstrap now has actual SQL/HTTP concurrency evidence, not a live native/OTP proof.

[ADR-024](../01-architecture/architecture-decisions/ADR-024-self-profile-text.md) and [the implemented contract](../03-api/self-profile-text.md) record a conservative active-self-only development implementation of approved text-profile management under ongoing autonomous-work authorization. This is not owner acceptance of R1, the unanswered optional preference, complete profiles, production identity or new cross-user/role permissions. Required pictures remain unfinished: no asset ID/FK shortcut, external URL, upload, complete-profile flag or unrelated-feature gate is added. Recovery, deletion/legal/media/reuse policy and inactive summaries remain separate.

ProfilesModule owns GET/POST/PATCH /v1/me/profile with current provider/account authorization and owner-derived SQL. A restricted one-profile/account migration enforces types, lengths and positive bigint versions; populated downgrade refuses data loss. Inputs normalize NFC/trim, reject normalized controls/surrogates and unknown/immutable/media fields; rider type is motorcycle/bicycle, optional vehicle text can be cleared explicitly and preserved on omission. The 80/160-code-point bounds and initial representation are reversible development choices in review. There is no caller account selector, other-user route, Leader override, automatic bootstrap or blind replacement.

Strong edit tags bind generated immutable profile identity plus decimal-string version. Atomic owner/identity/version UPDATE rejects competing edits, cross-profile and replaced-generation tags. Versions retain precision beyond Number's safe range. Missing/stale conditions use explicit safe 428/PRECONDITION_REQUIRED and 412/PRECONDITION_FAILED per HTTP standards, replacing the unaccepted draft's 409 stale-version recommendation for actual development code. Success is no-store with request ID/ETag and no cookie; errors omit profile tags/raw details. Express may generate unrelated weak error-body ETags; those are not edit preconditions. No automatic retry or idempotency retention policy is selected.

OpenAPI 0.3.0 and the broader draft/ownership notes distinguish actual text responses from proposed fuller profile/media/lifecycle contracts. No dependency/lockfile, frontend or native API change. Node 26.13.0 verification passed: backend TypeScript build and 61 checks; root lint/typecheck and 40 app tests. Hosted execution of the expanded 56-case integration suite remains pending after push. Thirteen added real SQL/HTTP groups cover ownership, duplicate/create races, same-version edits, generation binding, Unicode/optional text, input/format no-write behavior, inactive/unmapped access, constraints/downgrade and bigint precision; combined integration count is 56. External identity is stubbed at that boundary, with no real provider/phone/private-user data. Local Docker/native PostgreSQL limitations remain, so no local database pass is claimed.

Status: in review, not phase acceptance. Next: inspect actual hosted results and fix failures, then integrate the explicit development bootstrap/text-profile flow in the app using the approved light theme and required version-matched Expo docs. Missing backend/native Clerk configuration, production/provider/media choices and physical Android proof remain explicit; no key/template or default token claim will be silently weakened to force a live flow.

## 2026-11-14 — development profile client and private editor

Branch `task/p5-profile-client-flow` stacks on `task/p5-self-profile-text-api` (`e5978bf`). Exact parent [run 43554178500](https://github.com/mdzunayed/groupify/actions/runs/43554178500) passed all 61 backend checks, 56 real database/transport/HTTP integration cases, app checks and Android JavaScript export. The upstream identity fixture does not establish a live native session. Main remains unmerged; no owner phase acceptance is inferred.

Home now links to protected rider details. An explicit open action bootstraps the development account, reads the actual profile and shows either saved values or an empty form only after a correlated JSON 404. The text editor supports display name, motorcycle/bicycle and optional vehicle details using the shared Inter/light components. Required pictures remain explicitly unavailable; there is no complete-profile flag or new feature gate. [Setup and behavior](profile-client.md) distinguish this working development slice from unresolved R1–R4/media/visibility/lifecycle decisions.

The API client requires a trusted HTTPS public base URL; missing/unsafe configuration requests neither token nor data. It gets fresh default Clerk tokens without templates, uses SDK 58 named Expo fetch with cookie omission/redirect rejection, validates exact profile shape/full ETags and preserves bigint version precision. Tokens/raw provider/transport failures are not logged or rendered. Writes whitelist text fields. Synchronous guards prevent duplicate actions; authenticated account/session changes clear drafts and abort/ignore late responses. Leaving can cancel the client but does not promise rollback of a committed server write.

Save success requires a validated response. Conflicting or unconfirmed saves preserve text and require explicit reload before another save; reload explains that it replaces unsaved text. Correctable input stays editable, access denial clears private fields, and no write is retried automatically. Browser CORS/production endpoints/native claims are not silently configured or weakened to make the flow appear live.

SDK 58 index/fetch/Router/environment/testing and RN 0.88 input/scroll/accessibility plus current Clerk useAuth documentation were fetched before API work. No dependency/lockfile/native/backend runtime change. Node 26.13.0 `npm run check` passed lint/typecheck, 24 Node tests and 37 actual Router/UI tests (61 app checks). Eight new client groups and thirteen UI cases cover explicit access/configuration, credential policy, schema/tag validation, create/edit/conflict/unknown-result recovery, pending controls and private session transitions. Fixture HTTP and identity never reach a provider.

`npm run bundle:android` passed (1,494 modules), a JavaScript/assets export only. An isolated browser harness `/tmp/groupify-profile-preview` rendered the actual profile screen with fixture identity/HTTP. Chromium passed create/conflict/reload and reachable 48px controls at 320×568 with normal/simulated 2× text, without runtime errors; screenshots were inspected. A first harness check put a multiline field one rounded pixel below the viewport using nearest scrolling; explicit centered scrolling verified reachability without changing product code. Browser text simulation does not prove Android font scaling, TalkBack or native keyboard. Hosted CI for this branch awaits push; no new local database/device/live-auth result is claimed.

Status: in review. Missing configured development identity/trusted HTTPS API and physical Android device block live/native proof. Local Docker image extraction remains blocked by managed-daemon storage, while the parent hosted SQL suite passed. Drive T043 notes are updated separately after push. Next: inspect this branch's hosted checks, then investigate HTTP conditional-read behavior against the no-store profile contract before proceeding with other independent foundation work.

## 2026-11-14 — conditional profile response contract and current authorization proof

Branch `task/p4-profile-conditional-read-contract` stacks on `task/p5-profile-client-flow` (`a10bf12`). Exact parent [run 43556371997](https://github.com/mdzunayed/groupify/actions/runs/43556371997) passed all steps: 61 app checks, 61 backend checks, 56 actual PostGIS/Redis/transport/HTTP integration cases and Android JavaScript export. The app editor has hosted fixture/JavaScript evidence, not live provider/native/device proof.

A raw loopback HTTP probe reproduced a contract omission: ordinary GET returned 200, a matching If-None-Match returned empty 304, and an unrelated tag returned 200; the profile service ran for all three. No authorization bypass was reproduced. This is valid existing Express behavior under RFC 9110; no-store does not forbid conditional requests and still prohibits storage/reuse under RFC 9111. Runtime was preserved rather than changing HTTP behavior merely to match an incomplete schema.

OpenAPI 0.3.1 now describes the optional conditional header and bodyless 304 with current strong ETag, server UUID and no-store. The contract checker validates explicitly bodyless responses and rejects missing/drifting metadata or unexpected bodies. Actual raw HTTP tests cover matching/weak/list/wildcard tags, unrelated tags, service invocation and safe 401/403/404/503 failures despite matching conditions. A small test-only raw GET helper avoids fetch adding no-cache and masking this behavior. The app sends unconditional reads and adds no profile cache.

Two additional SQL/HTTP groups exercise current owned generation/version, other actors, absence, replacement and actual account deactivation/link removal/upstream rejection before conditional responses. They bring the committed integration suite to 58 cases; hosted execution awaits push. Node 26.13.0 backend build and all 64 checks passed; root lint/typecheck and 61 app checks passed. An initial run started before the contract file was updated due to a wrong working-directory path; the corrected contract and complete rerun passed. No dependency/migration/production runtime/native API change, new local database result or physical-device result is claimed.

Status: in review, not phase acceptance. Drive progress is updated after push. Missing actual development identity/HTTPS endpoint/device and managed local Docker storage remain; parent hosted integration is green. Next: inspect this branch's hosted 58-case run, then expose the already-authorized internal community-creation invariant through a narrow development HTTP contract, keeping invitations, role assignment/succession, ride permissions and public metadata policy explicitly unfinished.

## 2026-11-14 — default-off community creation HTTP preview

Branch `task/p6-development-community-create-api` stacks on `task/p4-profile-conditional-read-contract` (`afaaf05`). Exact parent [run 43556729335](https://github.com/mdzunayed/groupify/actions/runs/43556729335) passed 64 backend checks, 61 app checks, all 58 real PostGIS/Redis/transport/HTTP integration cases and Android JavaScript export. Conditional reads have hosted current-state/owner/generation evidence, not a live provider/device proof.

The approved community-creator/Leader invariant now has a concrete [name-only development HTTP preview](../03-api/development-community-creation.md), POST /v1/communities. Current mapped active identity determines creator; community and initial exact Leader membership commit atomically before 201. Output projects only new ID, normalized name and initial role, with no-store/server request UUID and no cookie or unimplemented Location/read route. Caller role/creator/account/media/query inputs are rejected. Existing NFC/trim/control/surrogate and 1–100-code-point core rules are unchanged, reversible engineering choices in review.

Inspection found the explicit open question in [user journeys](../00-product/user-journeys.md#organize-community-rides): “Who may create communities beyond the creator rule”. The preview therefore requires a separate exact GROUPIFY_DEV_COMMUNITY_CREATION_ENABLED=true plus development/test mode, defaults to unavailable, and remains unavailable in production even if opted in. Enabling identity alone grants no creation. Active-account eligibility is only a controlled-development preview assumption, not an accepted production permission. No app creation button, implicit provisioning, profile-completeness restriction, public listing/cross-user metadata, membership/role mutation, invitation or ride/location grant is added. Creator eligibility must be settled before the app flow.

Separate POST intentions create separate communities; no name uniqueness/population cap, replay TTL, automatic retry or idempotency policy is inferred. An uncertain write may already have committed; reconciliation/idempotency needs a concrete next increment before app integration. Creation records initial actor/time only; full membership audit, succession, shared-record erasure and legal policy remain unfinished. OpenAPI 0.4.0 and module/architecture/setup documentation describe the bounded preview rather than claiming P6 complete.

Node 26.13.0 backend TypeScript build and all 70 checks passed; root lint/typecheck and all 61 app checks passed. Six added HTTP/contract groups cover output projection, strict input, safe errors, actual disabled/production verification, exact default-off preview gates and absent future routes. Five SQL/HTTP groups stub only upstream identity for committed creator ownership, invalid-input no-writes, inactive/unmapped refusal, forced membership rollback and independent concurrent creation. They bring committed integration count to 63; execution awaits hosted CI after push. No dependency/lockfile/migration, Expo/native or app runtime change. Local Docker storage remains blocked; no local SQL/live Clerk/device result is claimed.

Status: in review, not phase acceptance. Drive T047 is updated after push. Next: inspect actual hosted 63-case results; continue independent security/dependency checks while keeping community eligibility and unconfirmed-write reconciliation as explicit app-flow dependencies. Actual development identity/HTTPS API/native claims, physical Android and remaining provider/media/lifecycle choices remain open.

## 2026-11-14 — scoped transitive dependency security maintenance

Branch `task/p2-transitive-dependency-security` stacks on `task/p6-development-community-create-api` (`509f3f4`). Exact parent [run 43557364235](https://github.com/mdzunayed/groupify/actions/runs/43557364235) passed 70 backend checks, 61 app checks, all 63 actual PostGIS/Redis/transport/HTTP integration cases and Android JavaScript export. Community preview remains default-off/non-production; creator eligibility is an unanswered owner question, not phase acceptance or a live app flow.

Current root audit initially reported 30 affected graph entries across three underlying advisories (29 moderate, one low); the backend reported zero. [The security snapshot](../06-testing/dependency-security.md) records current advisory/registry data and the fix scope. Root range-scoped overrides select glob14.0.4/minimatch11.0.5 only in the affected ranges, retaining legacy consumers. Their brace-expansion/path-scurry dependencies update, a matcher helper is added, and redundant nested trees disappear. Existing direct versions/ranges, backend lockfile, Node pin, runtime source and native configuration remain unchanged. No automatic major Expo/Clerk/Jest downgrade, local fork, script approval or integrity/TLS bypass is used.

After a fresh locked install, root audit reports nine low entries and zero moderate/high/critical. All remaining entries stem from Jest's deepmerge4.3.1 prototype-poisoning advisory, with no published fixed release; audit remains nonzero and is not clean. A bounded glob cancellation probe had zero post-rejection reads on both old13.0.7 and selected14.0.4, so no exploit reproduction/fix proof is claimed. Changes are based on advisory data and actual tooling compatibility checks.

Node26.13.0 fresh npm ci succeeded; root lint/typecheck, all61 app checks and Android JavaScript export (1,494 modules) passed. Existing install-script/deprecation notices remain; nothing was approved or hidden. Expo install --check reports eleven available SDK58 patch alignments and is not a pass here; those existing direct versions are unchanged by this security task and will be handled next through the supported Expo installer. No backend source changed or new local SQL/device/live-authentication proof is claimed. This branch's hosted checks await push.

Status: in review, not P2 acceptance. Drive T018 notes are updated after push. Next: inspect hosted compatibility results, then align the available SDK58 patches on a fresh branch and rerun clean-install/check/export proof. Unpatched low tooling advisory, owner creator eligibility, live identity/HTTPS API/native claims/device and managed local Docker storage remain concrete limitations; production/provider/media/lifecycle decisions remain open.

## 2026-11-14 — Expo SDK 58 package alignment

Branch `task/p2-expo58-patch-alignment` stacks on `task/p2-transitive-dependency-security` (`69599f3`). Exact parent [run 43557766444](https://github.com/mdzunayed/groupify/actions/runs/43557766444) passed all steps: locked installs, 61 app checks, 70 backend checks, all 63 actual database/transport/HTTP integration cases and Android JavaScript export. The security override compatibility has hosted evidence, without implying a clean audit or native/live/provider proof.

Expo's supported installer aligned eleven SDK58 packages, including Expo58.0.25 and Router58.0.31, while retaining React Native0.88.1/React19.3/Clerk/Jest/Node versions and prior security overrides. [The alignment record](../06-testing/expo58-patch-alignment.md) lists exact installed changes and limitations. Fifty existing lock paths change version through the installer, including required native/tooling minor changes; there are no new paths or same-version integrity changes, and only getenv is removed. Backend files/lock are unchanged.

The installer added default status-bar/browser CNG config plugins. Matching SDK58 plugin and CLI docs were fetched/reviewed. The app stays light; no root native project, new auth/template flow or location permission is introduced. New native dependency/configuration behavior still requires a development binary and physical Android proof; a JavaScript export is insufficient.

Node26.13.0 fresh npm ci passed. Online expo install --check now passes; root lint/typecheck and all61 app tests passed. Android JavaScript/assets export passed (1,474 modules), and expo config --type introspect resolved Android/iOS configuration in memory with the expected plugins/light mode and no generated native directories. A previous export/config terminal handle disappeared before completion collection, so the command was repeated and successful exit/output captured. Offline compatibility output was explicitly labeled unreliable by Expo and is not substituted for the online pass. Root audit remains nine low deepmerge graph entries, zero moderate/high/critical; unchanged residual advisory is not a clean audit.

Status: in review, not P2 acceptance. This branch's hosted checks and Drive T018 update follow push. Native/live Clerk/HTTPS API/device evidence and managed local Docker storage remain unavailable; creator eligibility remains unanswered and no app community creation is enabled. Next: inspect hosted SDK checks, then harden the existing phone/sign-out error presentation, whose current raw provider/error message passthrough needs a bounded reproduction and safe-message regression tests.

## 2026-11-14 — fixed authentication failure messages

Branch `task/p5-safe-authentication-errors` stacks on `task/p2-expo58-patch-alignment` (`ab4ef6b`). Exact parent [run 43567907836](https://github.com/mdzunayed/groupify/actions/runs/43567907836) passed locked installs, 61 app checks, 70 backend checks, all 63 actual database/transport/HTTP integration cases and Android JavaScript export. The aligned SDK/native packages have hosted JavaScript evidence, not a development binary, live session or physical-device acceptance.

A pure local probe confirmed that the existing helper reflected a synthetic marker from provider longMessage and generic Error.message. No real credential/private-data leak was observed or used. The updated shared helper selects fixed text for eight documented Clerk codes and a generic unknown-failure message; it no longer renders provider/transport text, metadata, stacks or causes. A private typed local error retains Groupify-owned missing-setup/additional-verification/incomplete-code instructions without trusting arbitrary Error instances. Top-level/first-array codes are handled safely, including malformed and prototype-looking values. No raw-error logging is added.

Phone send/verify/finalize and sign-out use this existing helper, so all paths receive the safer presentation. Incorrect/expired verification and unsupported-country have actionable fixed instructions. This does not verify Bangladesh delivery/pricing, bypass tasks/MFA, change activation/provider calls, retry/cooldown, session storage or backend authorization, or implement request throttling. Unknown provider errors deliberately lose raw detail; configured live/debug investigation must preserve the existing secret boundaries.

The initially guessed Clerk authentication-error URL returned 404; the official docs index supplied the current frontend error-code reference, which was fetched before selecting codes. SDK58 documentation was already fetched; no new Expo/native API/dependency/config/backend/migration change. Node26.13.0 root lint/typecheck, 26 Node tests and 39 actual Router/UI tests (65 app checks) passed. Two added Node groups cover synthetic-marker redaction and local instructions; existing send/verify/finalize/sign-out retry tests now assert fixed messages and no markers, with added expired/resend and unsupported-country/no-send cases. A rebuilt pure probe confirms both passthroughs are gone. Android JavaScript/assets export passed (1,474 modules). No SMS, real credentials, private user data, actual remote session or device proof is involved.

Status: in review, partial T046 security evidence only. Hosted checks/Drive update follow push. Server rate-limit policy/enforcement/tests, live OTP/native/provider evidence, recovery/deletion R1–R4 and phase acceptance remain unfinished. Nine low unpatched Jest/deepmerge audit entries remain; managed local Docker storage is unavailable while parent hosted SQL is green. Creator eligibility remains unanswered; “Continue” authorizes further work without answering that separate permission question. Next: inspect hosted checks, then continue independent light-theme/component integration and prepare the next safe roadmap slice without granting unresolved community, recovery or ride permissions.

## 2026-11-14 — approved Android launch identity exports

Branch `task/p3-android-launch-identity` stacks on `task/p5-safe-authentication-errors` (`746f777`). Exact parent [run 43568414536](https://github.com/mdzunayed/groupify/actions/runs/43568414536) passed 65 app checks, 70 backend checks, all 63 actual database/transport/HTTP integration cases and Android JavaScript export. Authentication failure redaction/guard cases have hosted fixture evidence, not real leaked-data, provider/SMS or physical-device proof.

Inspection found Expo starter launcher, adaptive layers, splash, favicon and iOS override still active in app.json despite the in-app approved vector. Four checked-in PNG format/size exports now use that exact helmet-and-road SVG; original paths/colors/source are unchanged. App display name is Groupify, opaque default/iOS icon and favicon use white, adaptive foreground/monochrome share the mark's transparent alpha, and splash uses the approved light background with a 160px mark. No app dark mode, typography redesign, production package ID or unrelated permission changes. Old starter assets remain intact but unreferenced by launch configuration.

[Asset/export notes](../../assets/brand/README.md) record dimensions, tool requirements and limits. The exporter uses existing Node/Playwright/Chromium developer tools plus ImageMagick only for opaque RGB PNG encoding, with no project dependency added. The local SVG converter's missing rsvg delegate prevented initial exports, including an attempted internal renderer; browser SVG rasterization resolved that infrastructure limitation without redrawing the identity. Its initial opaque-canvas PNG retained an alpha channel; the explicit RGB conversion fixed the platform-format check. Actual successful exports are 8-bit 1024px RGB icon, 1024px RGBA foreground/splash and 48px RGB favicon. Every visible adaptive pixel fits the conservative Android safe circle: maximum291.4px vs312.89px safe radius. Images were inspected, and two exports using the recorded local toolchain produced identical bytes. This is format/geometry evidence, not launcher rendering on a device.

Node26.13.0 root lint/typecheck and all65 existing app checks passed, as did Android JavaScript export (1,474 modules) and in-memory configuration introspection. No mirrored style/unit tests were added. A separate temporary CNG fixture using the real updated config/assets and explicit nonproduction example package ID completed Expo Android prebuild with no install. All25 generated launcher/splash PNG/WebP resources decoded, adaptive XML referenced foreground/monochrome, and generated colors/name matched white/light/Groupify; a generated launcher resource was inspected. Root android/ios directories remain absent. This generated resources only, not an APK, signing, emulator/device, Android12+ splash behavior or actual themed-icon proof. No backend source/lock/migration changed; no new local SQL/live-auth result is claimed.

Status: in review, not P3 acceptance. Hosted branch checks and Drive T024 notes follow push. Physical launcher masks/themed icons/splash/TalkBack and native/live authentication remain blocked by missing device/development binary/configuration; managed local Docker storage remains unavailable while parent hosted SQL is green. Nine low unpatched Jest/deepmerge findings persist. Creator eligibility, production/provider/media/lifecycle/ride decisions remain open. Next: inspect hosted results, reconcile stale P3 tracker statuses against the tested existing token/font implementation without accepting the phase, and continue the remaining independent UI/documentation work.

## 2026-11-14 — authentication light intro and typography integration

Branch `task/p3-auth-theme-token-integration` stacks on `task/p3-android-launch-identity` (`84279de`). Exact parent [run 43569325317](https://github.com/mdzunayed/groupify/actions/runs/43569325317) passed locked installs, 65 app checks, 70 backend checks, all63 actual database/transport/HTTP integration cases and Android JS export. Launch generation/resource inspection remains separate local CNG evidence, not an APK/device result.

The JavaScript intro now matches the approved native light splash with the existing full-color mark and dark status-bar content; timing/continue behavior is unchanged. Auth headings/descriptions, version metadata and request/sign-out alerts use Inter typography/spacing tokens. Feedback uses14/20 body-small rather than12/13px system-font defaults. Existing photo onboarding retains contrasting white copy; no app dark mode, navigation/provider/token/permission or request logic changes. No dependency/backend/native config change.

Node26.13.0 lint/typecheck and all65 existing app checks passed; Android JavaScript export passed (1,474 modules). A browser fixture using the actual auth screen at320×568 with normal/simulated2× text verified the light intro, loaded Inter, reachable48px inputs/actions,14/28px safe feedback, no synthetic raw failure text or runtime errors. Screenshots were inspected. Its first check asked for an unused lazily unloaded Inter400 face on the intro; checking/loading the face actually used fixed the harness assumption. No product font-loading bug or native-scaling proof is claimed. The fixture lives at /tmp/groupify-auth-theme-preview and mocks provider outcomes; committed Router tests separately prove routing with fixtures. No mirrored style tests or new live/device/backend result is added.

The overview and review index now reflect the actual current code rather than stale unfinished-app/old-test statements. Drive T024–T026 were reconciled to In Review from stale Not Started using the existing tested vector/tokens/fonts, with native acceptance still open. No phase was marked approved/complete. This branch's hosted checks and final tracker note follow push.

Next dependencies remain explicit: community creator eligibility and safe unknown-write reconciliation before its app flow; configured development Clerk/HTTPS API/default-native claims plus physical Android for live proofs; media ownership/access/erasure and R1–R4 for complete profiles/lifecycle; ride/member transitions and provider/transport policy for downstream features. Nine low unpatched tooling audit entries and managed local Docker storage remain limitations. Future work should use the latest unmerged review head, preserve owner acceptance and continue only where the relevant dependencies are satisfied.

## 2026-11-14 — portable backend container artifact

Branch `task/p4-backend-container-artifact` stacks on `task/p3-auth-theme-token-integration` (`c52beea`). Exact parent [run43570061472](https://github.com/mdzunayed/groupify/actions/runs/43570061472) passed65 app,70 backend,all63 actual database/transport/HTTP integration cases and AndroidJS export. All sixteen preceding tasks are pushed/hosted-green, still in review with no phase acceptance.

The [container guide](backend-container.md) records a multi-stage build pinned to the official Node26.13.0-bookworm-slim OCI index digest. Registry manifest inspection succeeded without layer extraction and confirmed the digest/platform metadata. A separate production dependency install, compiled code and migration files enter the non-root final stage; context allowlisting excludes environment/local output/test files. Container-only HOST enables port forwarding; source's loopback default is unchanged. Production mode, packaged liveness probe and explicit CMD preserve safe disabled development boundaries. No automatic migration, registry push, hosting/provider choice or deployment is added.

The new CI smoke step builds a UUID-owned image/container, uses read-only root/dropped capabilities/no-new-privileges and loopback-only ephemeral publication, executes actual HTTP/health command, checks exact Node pin/non-root/compiler omission/migration names, production503 responses despite development flags, and clean SIGTERM/log redaction across stdout/stderr. Cleanup targets only its exact fixture resources. The separate PostGIS/Redis integration remains63 cases and does not itself prove container-store wiring, production TLS, OS security, database backup/restore or a provider session.

Node26.13.0 local verification passed backend TypeScript build/all70 checks and root lint/typecheck/all65 app checks; smoke script syntax check passed. No app/native API, dependency/lockfile, migration or backend runtime source change. Local image build/run was not repeated against the known storage-blocked managed VFS daemon. Actual build/start/HTTP/shutdown and complete hosted regression evidence await push/CI; no image pass is inferred from the manifest, an open port or host-process unit checks. No verification was disabled and no shared Docker resources were pruned.

Status: in review, not P4 acceptance. Drive/hosted evidence is updated after push. Current limitations remain managed local Docker storage, missing live development identity/HTTPS/native claims and physical Android, unresolved provider/media/lifecycle/creator/ride decisions, and nine low unpatched tooling audit entries. Next: inspect actual hosted image results and repair failures before treating the artifact ready for review; keep deployment and production operating decisions separate.

## 2026-11-14 — complete empty migration-chain regression

Branch `task/p4-complete-empty-migration-cycle` stacks on `task/p4-backend-container-artifact` (`28cee3c`). Parent [run43571186540](https://github.com/mdzunayed/groupify/actions/runs/43571186540) passed the actual pinned image smoke,65 app/70 backend/all63 real integration and AndroidJS steps. The image reported exact Node26.13.0, non-root/read-only runtime, omitted compiler, four packaged migrations, production denial despite development flags and clean exit0. The follow-up accepts Nest's existing completed0/143 SIGTERM behavior without treating a forced kill as clean; image source is unchanged.

Inspection of the actual integration runner found its downgrade step covered only the newest migration. The added [full-chain regression](../06-testing/migration-cycle.md) requires an explicitly disposable target, matching history and empty current business tables, then uses the installed CLI's numeric down count for all local migrations. It checks history/tables disappear while PostGIS remains functional, then reapplies twice and checks the restored empty schema/history/extension. The current migrations' populated-data guards, transaction behavior and advisory locks stay enabled. This is no production rollback/data-recovery/erasure acceptance.

The owned Docker fixture sets a test-only disposable marker. A direct unmarked call refuses before database access; that negative preflight initially caught a discovery export imported from the wrong package root, which was corrected to the existing readiness subpath before publishing. The test runs in the existing serial file suite, avoiding overlapping fixture DDL. One new real SQL case brings committed integration count to64; actual execution awaits hosted CI, not inferred from the refusal probe or parent pass. No new library, lockfile, migration, production runtime/app/native API or deployment change.

Node26.13.0 backend TypeScript build/all70 checks and root lint/typecheck/all65 app checks passed. The corrected unmarked-target preflight and syntax check passed. Local Docker storage remains unavailable, so no new local database/image result is claimed. Drive T039 and final hosted evidence follow push. Status: in review, not P4 acceptance. Next: verify the hosted64-case result, preserve current review order and continue only where remaining live/provider/device/media/lifecycle/creator/ride dependencies are satisfied.

## 2026-11-14 — runtime image readiness with owned data stores

Branch `task/p4-container-store-readiness` stacks on `task/p4-complete-empty-migration-cycle` (`b2a0eb8`). Parent [run43572289282](https://github.com/mdzunayed/groupify/actions/runs/43572289282) passed actual image smoke,65 app/70 backend/all64 actual integration and AndroidJS export. The full empty-chain case executed successfully against PostgreSQL, preserving PostGIS and reapplying twice; this is not shared-data recovery or phase acceptance.

The existing actual-image smoke now has an explicit owned-store mode, invoked by the Docker runner after its serial64-case suite. It requires the disposable marker, exact random-project network pattern/matching Compose label, loopback primary fixture URLs and matching generated database credential. URLs are rewritten only for internal owned service names and passed through environment/key-only arguments, without provider keys, credential arguments, image layers or secret log fields. Invalid ownership/URL settings fail before Docker access; malformed URL errors do not reflect the input.

The configured image must return actual documented readiness200 against real PostGIS/Redis/migration history; standalone unconfigured mode continues to require503. Both keep production denial despite development flags, Node pin/non-root/read-only/compiler omission/migration-file/health-command checks and clean shutdown. Combined logs must omit the fixture password and synthetic request marker. Existing exact UUID container/image and Compose-project cleanup is retained; no unrelated data, network or image is pruned. No runtime image/source/dependency/schema/provider policy or production deployment change.

Node26.13.0 backend TypeScript build/all70 checks and root lint/typecheck/all65 app checks passed. Script syntax and bounded negative preflights reject unmarked, unrelated-network, malformed and remote URLs without Docker/database access or synthetic text reflection. These refusal probes do not prove the positive configured mode. Actual image/store execution awaits hosted CI after push; managed local Docker storage remains blocked and was not retried. The real SQL suite remains64 cases plus the image smoke modes, not a fabricated new SQL count.

Status: in review, not P4 acceptance. Drive T037/T038 updates and final hosted results follow push. Remaining material dependencies are actual development identity/HTTPS/native claims and physical Android; community eligibility/uncertain-write reconciliation, profile media/lifecycle/erasure, downstream ride/transport/provider policies; production operations and nine low unpatched tooling findings. Next: inspect configured-image readiness results and repair failures before treating the wiring proof as established.

## 2026-11-14 — internal immediate/scheduled ride drafts

Branch `task/p7-ride-draft-creation-core` stacks on `task/p4-container-store-readiness` (`9ec7880`). Fresh fetch still finds main at f571eb8 and the prior stack unmerged. Parent [run43573450197](https://github.com/mdzunayed/groupify/actions/runs/43573450197) passed65 app/70 backend/64 real integration cases, Android JavaScript export and both actual-container readiness modes (503 unconfigured,200 with owned PostGIS/Redis). No main merge or force-push occurred.

[ADR-025](../01-architecture/architecture-decisions/ADR-025-internal-ride-draft-creation.md) and [the internal contract](../02-database/ride-creation-core.md) define a partial P7 creation slice. RidesModule reuses the approved current-community Leader/Co-leader manage_rides transaction, retaining account/link/membership locks through commit. Separate UUID records reference permanent communities/verified creators; immediate has no schedule, scheduled requires a future instant against one captured PostgreSQL clock. The internal Date input is copied to UTC milliseconds. Only draft state is stored; creation never starts a ride, assigns a ride Leader/participant or grants active capabilities. No public route/UI, schedule horizon, population cap, provider decision or full lifecycle policy is introduced. Populated downgrade refuses data loss and the complete empty migration cycle now includes rides.

Node26.13.0: backend npm test passed TypeScript build/all74 checks; root npm run check passed lint/typecheck/all65 app checks (26 Node plus39 rendered Router cases). Four new local groups prove strict intent validation, existing management delegation/result shape, denial/schedule error handling and absence of public ride/participant/lifecycle routes. Eight new actual PostgreSQL groups cover committed immediate/scheduled drafts, database-clock schedules, approved roles/cross-community isolation, inactive/unmapped/rejected identity, multiple drafts per permanent community, SQL/FK/populated downgrade guards, deferred commit failure and observed membership demotion contention. The combined real suite is72 cases and awaits this branch's hosted execution; local managed Docker storage remains blocked, so no local database/image pass is claimed.

Status: in review, partial T053/T054/T055 only; neither P6 nor P7 is accepted/complete. Hosted SQL/image results and Drive tracker follow push. OD-14/OD-21 ride leadership/start/end authority, participants/join/leave, activation/end, destinations/breakpoints, notifications and cross-user visibility remain unfinished. Existing live identity/HTTPS/native claims/device, creator eligibility, profile media/lifecycle/erasure, production providers/operations and residual nine low tooling audit findings remain. Next: inspect the72-case hosted result and both image modes before taking the next independent task.


## 2026-11-14 — community-authorized internal ride lifecycle

Branch `task/p7-community-ride-lifecycle` stacks on `task/p7-ride-draft-creation-core` (`d659132`). Parent [run43594874890](https://github.com/mdzunayed/groupify/actions/runs/43594874890) passed all65 app/74 backend/72 actual integration checks, Android JS export and both actual-image modes with five migrations (503 unconfigured,200 owned PostGIS/Redis). Drive T053/T054/T055 notes were updated/read back with those results; partial In Review only.

The owner answered the pending authority question: “Community Leader/Co-leaders manage start and end”. Business rules/open decisions record this partial OD-14/OD-21 resolution; it does not accept P7 or settle participants, other roles, cancellation/reopening or location access. [ADR-026](../01-architecture/architecture-decisions/ADR-026-community-ride-lifecycle.md) and [lifecycle scope](../02-database/ride-lifecycle-core.md) describe internal explicit draft -> active -> completed transitions. Current active-account/community locks and a scoped ride row lock serialize commands through commit. Start on active/end on completed safely return current metadata after fresh authorization; end on draft/start on completed conflict. Both modes require explicit start; planned time never auto-activates or adds a separate permission. Manual early scheduled start is a reversible implementation behavior in review. Creation/start/end never creates participation or consent.

A preserving migration adds server start/end instants and derived actor IDs, enforces state/timestamp/actor consistency and restricted actor FKs, and refuses non-draft downgrade to protect history. Clock instants cannot precede their stored predecessor, without claiming monotonic duration. No HTTP/app route, communication/location/SOS/PTT capability, scheduler, notification, cancellation/reopen, participant or concurrency cap is added. Shared-record/actor erasure remains open; detailed-location retention stays independently30 days subject to actual legal obligations.

Node26.13.0 backend npm test passed TypeScript build/all77 checks; root npm run check passed lint/typecheck/all65 app checks. Three new unit groups cover delegation/derived actor/frozen output, malformed/missing/denied cases and retries/conflicts; public ride start/end routes remain absent. Eight added actual PostgreSQL groups cover both modes and community roles, safe retries/current authorization, inactive/unmapped/rejected identities, resource isolation, concurrent commands, observed demotion locking, existing-draft preserving migration roundtrip/constraints/FK/populated downgrade and deferred start/end commit failure. The full real suite is80 cases and awaits this branch's hosted execution; managed local Docker storage remains blocked, with no local SQL/image pass claimed.

Status: in review, partial T059 only; no phase accepted/complete. Hosted/Drive updates follow push. Next: verify80 real cases and both image modes, then expose the approved development ride operations with strict scoped HTTP contracts while preserving unfinished join/leave, notifications, route and active-capability boundaries. Live identity/HTTPS/default native claims/device, profile media/lifecycle, creator eligibility, production/provider/operations and residual low audit findings remain separate limitations.

## 2026-11-14 — scoped development ride HTTP commands

Branch `task/p7-development-ride-commands` stacks on `task/p7-community-ride-lifecycle` (`b525ac4`). Parent [run43595486779](https://github.com/mdzunayed/groupify/actions/runs/43595486779) passed all65 app/77 backend/80 actual integration cases, Android JS export and both actual-image readiness modes with six migrations. Drive T059 records the owner's community start/end decision, internal scope and hosted results, with bounded readback; partial In Review only.

[Development ride commands](../03-api/development-rides.md) and implemented OpenAPI0.5 now expose POST `/v1/communities/{communityId}/rides` and POST scoped `/{rideId}/start`/`end`. They present the existing approved current community Leader/Co-leader transactions without a new grant or preview flag; the existing exact development identity opt-in remains disabled by default and unavailable in production. Creation accepts exact mode-only or canonical UTC-millisecond scheduled JSON, converts real calendar dates to internal Dates and leaves the final future check to PostgreSQL. Start/end accept empty body/JSON object only, return200 after commit and preserve current idempotent transition rules. Query/account/role/state/participant/tracking selectors are refused. Explicit whitelist responses contain only committed ride metadata, fresh request IDs and no-store; no cookie/redirect, actor/profile data or membership assertion.

Node26.13.0 local backend npm test passed build/all84 checks; root npm run check passed lint/typecheck/all65 app checks. Seven added controller/contract groups cover serialization/Date conversion, strict intents/calendar normalization, empty lifecycle commands, safe failures, real disabled/production refusal, response-schema drift and absent unrelated endpoints. Seven added actual SQL/HTTP groups cover both modes/roles, invalid/elapsed inputs, role/resource isolation, inactive/unmapped/rejected identities, fresh-authorized retries/conflicts, deferred create/start/end commit rejection and racing correlated requests. Combined hosted real suite is87 cases, pending after push. Actual-image smoke now also asserts all three ride commands refuse production access even with development flags enabled. Managed local Docker storage remains unavailable; no local SQL/image pass is claimed.

Status: in review, partial T054/T055/T059; no phase accepted/complete. No app flow, listing/detail, join/leave, other roles, route/map, notifications, tracking or communication grant. Separate create POSTs remain separate intentions, with no blind retry/unknown-write reconciliation promise. Live identity/HTTPS/default-native claims/device, creator eligibility, profile media/lifecycle, production providers/operations and residual low tooling findings remain. Next: inspect hosted87 cases and image refusals, then continue the independent destination/breakpoint representation without selecting a map/routing provider or active-route behavior.

## 2026-11-23 — internal destination and breakpoint representation

Local branch `task/p7-ride-route-representation` continues from `task/p7-development-ride-commands` at `f630d0c`. All 45 remote branch tips observed during this task are ancestors of that base. Its [hosted workflow](https://github.com/mdzunayed/groupify/actions/runs/43596168402) reports success. The Drive tracker was inaccessible through the current network policy, so the repository's latest handoff supplied this increment's scope.

[ADR-027](../01-architecture/architecture-decisions/ADR-027-ride-route-representation.md) and the [internal route contract](../02-database/ride-route-plan.md) document an optional WGS84 destination and ordered breakpoint coordinates. RidesModule exports current-manager reads and whole-plan draft replacement. The existing active-account/community transaction and ride row lock serialize replacement with lifecycle transitions. Expected revisions prevent lost concurrent edits. Inputs are copied before authorization yields, and outputs are deeply frozen. Draft-only editing is an implementation choice for review. Existing and completed rides receive empty revision-zero plans during migration. SQL validates exact shapes, coordinate bounds and nonnegative revisions. Downgrade refuses edited plans, including plans subsequently cleared.

Node 26.13.0 local validation passed root lint/typecheck and all 65 app tests, backend build and all 89 checks, all 96 real PostGIS/Redis integration cases, the complete empty migration cycle and Android JavaScript/assets export. Nine new real integration groups cover both ride modes, coordinates/order/repetition, replacement/clear, authorization/isolation, SQL rejection, stale and competing edits, populated history, lifecycle races, observed membership-demotion locking, deferred commit rejection and preserving/guarded migration. Five unit groups cover input and result boundaries. Switching from main initially left cached Expo route types without `/profile`. Starting Expo regenerated the ignored types and the complete root checks then passed.

Docker storage works in this instance. The first image build failed because its npm install lacked trust for the session proxy CA. Following the cloud runtime guidance, a temporary Dockerfile mounts that CA through a BuildKit secret during dependency installation with TLS verification enabled. Both image smoke modes then passed with seven migrations, non-root/read-only runtime, omitted compiler, production refusal of development commands and clean exit. Unconfigured stores returned readiness 503 and the isolated migrated PostGIS/Redis fixture returned 200. The validation helper is under `/tmp/groupify-container-validation`. The checked-in Dockerfile uses its existing build trust configuration. All test-owned containers, volumes and networks were removed by the runners.

This increment is prepared locally for review. P7 acceptance, route HTTP/app contracts, map/routing providers, active rerouting, arrival behavior and participant capabilities remain pending. Planned-coordinate retention and erasure need treatment in the exposure contract. Live provider/SMS/native-device evidence and the previously recorded product decisions remain separate roadmap work.

## 2026-11-23 — community ride workflow and lifecycle event feed

Local branch `task/p7-ride-workflows` continues from the committed P7 route representation at `b3eba19`. The owner approved current community members viewing and explicitly joining/leaving active rides, inherited community roles, and community creation by any active signed-in rider. [ADR-028](../01-architecture/architecture-decisions/ADR-028-community-ride-workflows.md) records the implementation. The uploaded master plan and tracker show T054–T060 as P7. Their current implementation is prepared for review, with the full task list preserved in [the roadmap](project-roadmap.md).

The development app now supports community creation/discovery, immediate and scheduled drafts, planned destination/breakpoints, role-scoped route replacement, explicit start/end, current-member join/leave, current ride/history reading and foreground lifecycle notices. Matching UUID creation keys permit safe retry after uncertain responses. Whole-route revision checks prevent lost edits. Current account and membership are rechecked on each backend request. A shared active-participant guard refuses drafts, completed rides, departed participants and revoked members. Joining does not consent to tracking. The events trigger stores created/started/ended changes in the ride transaction using a per-community commit-ordered cursor. The app establishes a baseline before listing rides and polls while foregrounded. No push/device-delivery claim is made; P11 owns push and chat.

Node 26.13.0 verification passed root lint/typecheck, 26 Node unit checks, 50 rendered Router checks, backend build/90 checks, 111 actual SQL/HTTP integration cases, the nine-migration empty roundtrip, both actual container modes (readiness 503 without configured stores and 200 with owned PostGIS/Redis), and Android JavaScript/assets export. Chromium exercised community/ride creation, ordered route editing, start, join/leave, completion and narrow viewport against the actual backend/PostGIS with only upstream identity stubbed. The browser had no page errors. These checks do not substitute for a live Clerk session, HTTPS deployment, physical Android, background execution or owner acceptance.

The Drive folder remains unreachable through this environment's proxy (CONNECT 403). The saved network-policy draft includes Drive/docs domains but needs publication outside this workspace. An updated, preserving workbook copy is at `/workspace/Groupify-Project-Tracker-updated-2026-11-23.xlsx`; P7 and T054–T060 are marked In Review, not Complete or Approved. P8 is now In Progress. Provider terms/pricing and licensed offline map access remain P8 dependencies. The original ZIP and tracker were preserved.

## 2026-11-23 — Phase 8 native waypoint preview foundation

Local branch `task/p8-map-route-foundation` starts from the pushed P7 workflow head `c33f4e1`. [ADR-029](../01-architecture/architecture-decisions/ADR-029-map-renderer-foundation.md), the [map foundation](map-route-foundation.md) and [provider evaluation](map-provider-evaluation.md) record the first P8 increment. MapLibre React Native 11.5.1 is installed with its Expo config plugin. Android displays a locally styled waypoint preview and lets managers select a draft destination or append a breakpoint by tapping the map. The saved points are connected only by straight dotted links. Expo Go, web and iOS keep a truthful text fallback. No tile provider is configured, and the default map makes no tile request or GPS access.

The MapLibre library requests coarse/fine location permissions in its Android manifest. Expo `blockedPermissions` removes both until the P9 consent implementation. A temporary SDK58 Android prebuild succeeded and produced both `tools:node="remove"` entries. Root lint/typecheck and76 app checks passed; Android JavaScript/assets export included the MapLibre module. There is no Android SDK or physical device here, so native runtime rendering, manifest merger outcome in a final APK, accessibility and background behavior are not claimed.

P8 remains In Progress. T061 and T064 are in review as partial implementation, T062 and T067 are in progress, and T063/T065/T066 have no implementation. Official current tile/routing/geocoding pricing, license, attribution, quotas, Bangladesh coverage and offline/cache rights could not be verified because the managed proxy returns CONNECT 403 for provider domains. The updated tracker copy is `/workspace/Groupify-Project-Tracker-updated-2026-11-23.xlsx`; the editable Drive folder remains inaccessible. Provider selection, real road routes, geocoding, cache/offline access and Android device validation remain the next P8 dependencies.

## 2026-11-23 — Phase 9 explicit ride location consent foundation

Branch `task/p9-tracking-consent-core` continues from the P8 foundation at `fdac6d2`. [ADR-030](../01-architecture/architecture-decisions/ADR-030-ride-location-consent-boundary.md) and the [development API contract](../03-api/development-location-consent.md) document a separate, explicit rider consent record. Granting requires a current community member who is participating in an active ride. The development endpoint reads or changes only the caller's consent. A transactional guard is available for future location ingestion. SQL revokes consent on leave, ride completion, membership removal and account deactivation, and retries do not reset an unchanged consent timestamp. Rejoining requires a fresh grant. This increment does not request Android permission, collect a coordinate, upload location or show a live map.

Node 26.13.0 validation passed root lint/typecheck, backend build and 90 checks, 116 real PostGIS/Redis integration cases, the complete ten-migration empty cycle, and the actual production container image smoke test with migrated stores. The image ran non-root and read-only, returned readiness 200, refused development endpoints in production and shut down cleanly. The five new integration cases covered grant/revoke and safe retries, participation and community isolation, automatic revocation, lock ordering, strict requests, failed-commit rollback and guarded downgrade. A consent-specific UUID validation bug found in the first run was corrected before these passing results. Test-owned Compose resources were removed.

P9 remains In Progress. The tracker tasks T068–T076 cover device permissions, foreground/background GPS, adaptive recording, offline synchronization, shared maps, indicators and retention; none is complete from this server-only foundation. Physical Android behavior, actual OS permissions and location sharing still require implementation and device evidence. The editable Drive folder remains inaccessible through the current proxy, so the preserving workbook copy in `/workspace/Groupify-Project-Tracker-updated-2026-11-23.xlsx` records the local phase status.

## 2026-11-23 — Phase 9 scoped sample ingestion and retention command

Branch `task/p9-location-sample-foundation` continues from consent commit `35db31f`. [ADR-031](../01-architecture/architecture-decisions/ADR-031-development-location-sample-ingestion.md) and the [sample API contract](../03-api/development-location-samples.md) define a development upload of one client-generated, ride-scoped location sample. Active account, membership, ride participation and the separate current consent are checked within one SQL transaction. The point must follow the current grant and ride start, be within 30 days, and have bounded coordinates and accuracy. Matching sample-ID retries return the original receipt. The response omits coordinates and other riders. No shared location read API exists yet.

The eleven-migration schema stores six-decimal coordinates and a receipt time. A bounded `npm run location:purge` command deletes points older than 30 days by capture or receipt time, and a populated downgrade is refused. The purge command is not scheduled in a deployment, so T076 is In Progress only. Server ingestion is a prerequisite for T073 synchronization, which has no client implementation. This development route does not request device permission or collect GPS by itself; production identity disables it.

Node 26.13.0 root lint/typecheck, backend build and 90 checks passed. All 119 real PostGIS/Redis integration cases, including three new sample/retention groups, passed; the eleven-migration empty roundtrip passed. The first test run found Nest's default POST 201 response, which was corrected to the documented 200 before the passing run. The actual production image smoke passed with migrated stores, non-root/read-only runtime, development endpoints refused and clean shutdown. Test-owned Compose resources were removed. Physical device, production deployment and owner acceptance remain open.

## 2026-11-23 — Phase 9 explicit Android foreground sharing

Branch `task/p9-foreground-sharing` continues from sample-ingestion commit `e609b03`. [ADR-032](../01-architecture/architecture-decisions/ADR-032-foreground-ride-location-sharing.md) and the [foreground slice guide](foreground-ride-location.md) describe a separate start action for joined riders on active rides in Android development builds. The app asks for foreground OS permission, records separate ride consent, then watches foreground location and sends one sample at a time. It displays waiting, local capture and server acknowledgement without claiming remote rider display. Denied permission makes no consent request; failed uploads stop collection. Leaving the screen, starting a ride command or backgrounding removes the native watcher and attempts revocation. If revocation cannot be confirmed, the UI shows a retry path. Web, iOS and Expo Go show a truthful fallback; no background service, offline queue or shared map is implemented.

SDK58-compatible `expo-location` 58.0.22 was installed through Expo. The app config removed P8's temporary coarse/fine permission blocks and configured no background location or foreground service permission. A clean temporary Android CNG prebuild produced only coarse/fine location permission entries in the app manifest; no native directories were added to the repository. Android JavaScript/assets export passed. Root lint/typecheck, 26 Node app checks and 57 rendered Router checks passed; focused tests cover permission denial, explicit grant then sample receipt, unmount/background stop, failed-upload stop and client receipt binding. No physical Android device, final APK manifest merger, live identity session or production sharing evidence is claimed.

P9 remains In Progress. T068 and T075 are in progress as partial Android foreground permission and local/uploaded status flows. T069/T070 and T071–T074 remain unfinished; T076 has a tested manual purge command but no deployed schedule. The current fixed 10-second/10-metre native hints are not an adaptive update policy. The updated local tracker copy records these limits while the editable Drive folder remains blocked by the managed proxy.

## 2026-11-23 — Phase 9 current participant location visibility

Branch `task/p9-live-location-read` continues from Android foreground commit `38b3905`. [ADR-033](../01-architecture/architecture-decisions/ADR-033-ride-scoped-last-known-locations.md) and the [development read contract](../03-api/development-live-locations.md) describe a ride-scoped recent-position page. The caller must currently participate in an active ride. The server includes only current active accounts with current community membership, participation and an unrevoked consent, using their latest point after the most recent grant and join and within 15 minutes. Eligible account, membership, participation and consent rows stay locked until the read transaction completes. Leave/end serialize through the ride lock. The response contains no profile name or historical path, and pages cover up to 50 eligible participants.

The app exposes **Show current rider locations** only for a joined active rider. It polls while foregrounded, drains bounded pages and clears points on hide, background or any failed refresh. It labels point age and distinguishes server-reported locations from proof that anyone viewed them. Android development builds display coordinate markers on the same bundled blank MapLibre style as the route preview when no provider is configured; web/iOS list current points. There is no selected licensed basemap, offline replay, background collection or device proof. The 15-minute visibility and 15-second polling values are technical review defaults.

Node 26.13.0 verification passed root lint/typecheck, 26 Node app checks and 60 rendered Router checks; backend build and 90 checks; 122 real PostGIS/Redis integration cases; the eleven-migration empty cycle; and the actual production image smoke with migrated stores, non-root/read-only runtime, development routes refused and clean shutdown. New database cases cover authorization, post-revoke/leave/rejoin visibility, revocation locking and page advancement across 51 consented participants. Android JavaScript export completed. The local tracker marks T072/T074 as partial in-progress work; local offline recording, geographic basemap rights and physical Android evidence remain open.

## 2026-11-23 — Phase 9 encrypted pending location queue

Branch `task/p9-offline-location-queue` continues from current-location read commit `671da53`. [ADR-034](../01-architecture/architecture-decisions/ADR-034-encrypted-foreground-location-queue.md) defines a scoped Android SQLCipher queue with a device-only SecureStore key and an explicit cipher availability check before any queue write. Foreground GPS samples are queued before upload and removed after a server receipt. Network or temporary server errors pause collection, preserve the encrypted point and retry for up to five minutes while the ride screen remains open. Stop, screen exit, backgrounding, permanent upload errors and retry expiry clear local pending points and attempt consent revocation. The UI distinguishes queued, uploaded and cleanup-uncertain states. This is bounded foreground retry, not continuous offline or background recording.

Expo SDK 58 `expo-sqlite` was installed through Expo (`~58.0.17` range, 58.0.18 resolved). A clean temporary Android CNG prebuild set `expo.sqlite.useSQLCipher=true`; its app manifest listed coarse and fine location permission, with no background or foreground-service permission. Android JavaScript/assets export passed. Root lint/typecheck, 26 Node app checks and 62 rendered Router checks passed, including a mock test that refuses plaintext SQLite and a network-failure retry test. No Android device, final APK/database inspection, live identity or production deployment was available. Backend code and the prior 122-case SQL suite did not change in this increment.

P9 remains In Progress. T072/T073 gain partial local queue and bounded foreground retry behavior; T076 gains local purge on database open but still needs an operational schedule and stronger device retention evidence. T069/T070/T071 and full offline synchronization remain unfinished. P8 map provider terms, physical device proof and Drive publication remain blocked by the environment/network inputs already recorded.

## 2026-11-23 — Phase 9 adaptive foreground GPS hints

Branch `task/p9-adaptive-foreground-gps` continues from encrypted queue commit `1929559`. [ADR-035](../01-architecture/architecture-decisions/ADR-035-adaptive-foreground-location-policy.md) defines a conservative moving/stationary policy: High 10-second/10-metre hints initially; Balanced 60-second/zero-distance hints only after three reliable stationary speed readings; immediate or repeated credible movement restores High. A three-minute foreground probe prevents indefinite low-frequency tracking if no callbacks arrive. Uncertain speed or accuracy retains the moving profile. Watcher reconfiguration failure stops collection and attempts local/remote cleanup.

Root lint/typecheck, 26 Node checks and 65 rendered Router checks passed. Focused tests exercise the policy thresholds, uncertain readings, foreground watcher switches and cleanup flow. No new native permissions, backend route, schema or dependency was added. Actual Android cadence, battery impact, motion accuracy and user-facing quality remain unverified without a device. T071 moves to In Progress as a partial foreground implementation; T069/T070 background service/GPS and P9 acceptance remain open.

## 2026-11-24 — Phase 10 internal speaker arbitration boundary

Branch `task/p10-speaker-arbitration-core` continues from adaptive foreground GPS commit `312503d`. [ADR-036](../01-architecture/architecture-decisions/ADR-036-internal-ride-speaker-slot.md) adds a single PostgreSQL speaker slot per ride, current active-participant authorization, idempotent same-session claims and a generation value required for release. Competing sessions conflict; leave, ride end, member removal and account deactivation clear the occupied slot within their SQL transactions. Populated downgrade is refused. There is no speaker-duration timeout, public PTT route, media transport, app microphone or claim that the slot enforces audio. Role priority, verified disconnect recovery and media-side fencing remain unresolved.

Node 26.13.0 backend build/all90 checks and root lint/typecheck/26 Node/65 rendered Router checks passed. The full owned PostGIS/Redis suite passed126 actual integration cases, including four new speaker-slot cases for idempotency, concurrency, transactional release and guarded downgrade. The twelve-migration empty cycle passed, and the actual production image smoke passed with migrated stores, non-root/read-only runtime, readiness200 and development routes refused. Test-owned Compose resources were removed. Hosted CI evidence could not be inspected through the current GitHub API proxy. P10 and T078/T079 are In Progress only; transport selection, role priority, liveness and physical audio/device proof remain open.

## 2026-11-24 — Phase 11 internal ordered ride text ledger

Branch `task/p11-ride-text-messages-core` continues from speaker-slot commit `ecbf190`. [ADR-037](../01-architecture/architecture-decisions/ADR-037-internal-ride-text-ledger.md) and the [database contract](../02-database/ride-chat-core.md) describe an internal service for current active-ride participants. It validates bounded Unicode text and a UUID request key, serializes same-key retries, assigns a committed per-ride sequence and pages up to 50 messages after a canonical cursor. Exact retries return the original receipt; changed text under the same key conflicts. The migration refuses populated downgrade. There is no public route, client messaging, delivery/read status, announcement, WebSocket, push, offline queue or retention policy in this slice.

Node 26.13.0 backend build/all90 checks and root lint/typecheck/26 Node/65 rendered Router checks passed. The owned PostGIS/Redis suite passed131 actual integration cases, including five new chat cases for exact and concurrent retries, ordered concurrent sends, pagination, authorization changes, invalid text and guarded downgrade. The thirteen-migration empty cycle passed. The actual production image smoke passed with migrated stores, non-root/read-only runtime, readiness200, development routes refused and clean shutdown. Test-owned Compose resources were removed. P11 and T086/T090/T092 are In Progress as internal foundations only; rider-visible messaging and acceptance remain open.

## 2026-11-24 — Phase 10 Member speaker preemption

Branch `task/p10-member-speaker-preemption` continues from internal chat commit `2818cd8`. The owner answered “Interrupt the Member” when asked whether a Leader or Co-leader should interrupt a speaking Member. [ADR-038](../01-architecture/architecture-decisions/ADR-038-member-speaker-preemption.md) and the product rules record that partial OD-13 decision. The internal speaker slot now stores the current role; a current Leader or Co-leader atomically replaces a Member's control claim and advances its fence. Members cannot preempt, and Leader/Co-leader peers cannot preempt one another under this narrow rule. Membership role changes refresh an occupied slot transactionally. This is not an audio handoff; there is no media transport or enforcement at the publisher, app PTT control, notification, locked-screen behavior or stale-session recovery.

Node 26.13.0 backend build/all90 checks and root lint/typecheck/26 Node/65 rendered Router checks passed. The owned PostGIS/Redis suite passed135 real integration cases, including four new priority cases for Member interruption, peer conflict, role change, racing claims and guarded migration downgrade. The fourteen-migration empty cycle and actual production image smoke passed with migrated stores, non-root/read-only runtime, readiness200 and development routes refused. Test-owned Compose resources were removed. P10 and T080 remain In Progress; actual single-speaker audio and device evidence are still required.

## 2026-11-24 — Phase 11 development ride chat API and rider view

Branch `task/p11-text-message-api` continues from Member priority commit `b43eb59`. [ADR-039](../01-architecture/architecture-decisions/ADR-039-development-ride-chat-flow.md), the [HTTP contract](../03-api/development-ride-chat.md) and OpenAPI0.11 expose strict scoped GET/POST text operations to currently joined active participants under the default-off development identity boundary. POST returns only a committed server receipt and accepts exact UUID-key retries. GET pages forward or loads the latest 50 messages. The app opens chat on rider action, polls while foregrounded, clears displayed text on failed refresh/background and reuses the exact in-memory request key and text after an uncertain send. It labels server acceptance separately from delivery or reading. There is no durable offline queue, WebSocket/FCM, receipt status, announcements or completed-ride history.

Node 26.13.0 backend build/all90 checks and root lint/typecheck/26 Node/72 rendered Router checks passed. The owned PostGIS/Redis suite passed136 actual integration cases, including a new real HTTP contract case covering scoped send/read, exact retries, malformed selectors and access loss. The fourteen-migration empty cycle and actual production image smoke passed with readiness200, development routes refused, non-root/read-only runtime and clean shutdown. Android JavaScript/assets export passed. Test-owned Compose resources were removed. No live Clerk session, physical Android or recipient delivery/read evidence exists. P11 and T086/T090/T092 remain In Progress; T087–T089/T091 and full P11 acceptance remain open.
