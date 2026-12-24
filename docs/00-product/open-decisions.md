# Open decisions

Every question in the tables is an **Open question**. None is an approved product requirement, provider selection, or permission. Research can compare candidates, but approved decisions must be recorded before downstream implementation depends on them; architectural decisions require an ADR. Resolve the repository conflicts without changing an approved technology or product direction unless the product owner explicitly authorizes the change.

## Technology and repository alignment

| ID | Open question |
| --- | --- |
| OD-03 | Which hosting provider and hosting architecture are approved, and can they satisfy the infrastructure planning allowance? |
| OD-04 | Which production OTP/SMS provider and delivery arrangement are approved? MongoDB account login with fixed test OTP `222222` is approved for development/test only; the [authentication guide](../authentication.md) does not establish production delivery or phone ownership. |
| OD-05 | Which map rendering, tile, routing, and geocoding providers are approved, including licensing, usage limits, and cost? |
| OD-07 | What exact dependency versions will be approved for the selected implementation? |
| OD-08 | How will required background and locked-screen PTT be validated and supported on Android? |

## Product and operational decisions

| ID | Open question |
| --- | --- |
| OD-09 | What are the maximum community and ride memberships? |
| OD-10 | What thresholds and conditions control adaptive GPS updates? |
| OD-11 | What are subscription prices and feature limits, and what is the final free/premium feature matrix? SOS, essential communication, and basic navigation remain free. |
| OD-12 | How are offline synchronization conflicts detected and resolved, including delayed location data? |
| OD-13 | How do Leader/Co-leader peers interact, is there a waiting queue, and how are stale or disconnected speaking sessions recovered without an automatic speaking-duration timeout? The owner approved interrupting a Member. |
| OD-14 | How are community and ride membership, other leadership assignments, role changes, succession, and invitations handled? Community Leader/Co-leader start/end authority was confirmed2026-11-14; other role boundaries remain open. |
| OD-15 | Which roles can make announcements beyond the approved Leader capability or resolve emergencies beyond the approved Leader and Co-leader capabilities? What are the access boundaries for historical locations? Active ride participants may use chat, trigger SOS, and view opted-in live locations. |
| OD-16 | What event starts the 30-day detailed-location retention period? How are local copies, last-known location, already recorded data, and delayed synchronization handled, including after a member leaves or a ride ends, while preserving the approved active-ride sharing boundary? |
| OD-17 | How does account recovery work, what data must be retained for legal reasons, and how do deletion and recovery affect shared community, ride, and emergency records? |
| OD-18 | **Partially resolved 2026-11-30:** send SOS with location marked unavailable when neither live nor last-known location exists. Emergency-history retention duration and what “Cancel SOS” means relative to resolution remain open. Offline SOS is queued for automatic retry with delivery unconfirmed; exact retry windows and expiry remain open. |
| OD-19 | Which remaining design details are approved, including the reference's “Admin” label, dark mode, and any interpretation of “Nearby riders” that would breach the active-ride location boundary? The reference's PTT “Release to stop” conflicts with the approved tap-again interaction. The owner selected the helmet-and-road logo and Inter typography. |
| OD-20 | What are the approved profile details, OTP interaction parameters, and country-code defaults? Existing screen behavior does not by itself approve them. |
| OD-21 | What are the remaining ride lifecycle, route/breakpoint, and basic-navigation behaviors beyond approved community Leader/Co-leader start/end authority? |
| OD-25 | What Expo-native boundary will retain Room, Coroutines, Flow and the Kotlin direction, and what Material 3 implementation and Android device range will be approved? |
| OD-26 | What observability, backup/restore, release, support and incident responsibilities and evidence are required for the eventual deployment? No owners or targets are assigned. |
| OD-27 | Is the prepared GitHub Actions workflow and its branch-protection use approved for the observed GitHub repository? Hosted run [43541591598](https://github.com/mdzunayed/groupify/actions/runs/43541591598) passed at `7aaf588`; this evidence does not approve branch-protection settings or accept a phase. |

## Resolved decisions

**Approved outside services — OD-06 resolved, live updates and notifications chosen, OD-03 and OD-04 deferred on
2026-12-24.** Asked to choose the outside services that were blocking features, the owner answered:
- **PTT voice: Agora** ([ADR-084](../01-architecture/architecture-decisions/ADR-084-agora-ptt-voice.md)).
- **Live updates and notifications: WebSocket + FCM.** Groupify's own `/v1/events` socket carries ride change hints
  ([ADR-082](../01-architecture/architecture-decisions/ADR-082-ride-signals-websocket.md)). Firebase Cloud Messaging carries
  notifications while the app is closed ([ADR-083](../01-architecture/architecture-decisions/ADR-083-fcm-push-notifications.md)).
  Accepting the plan approved the new `push_devices` table.
- **Hosting (OD-03): not yet.**
- **Production SMS login codes (OD-04): not yet.** The fixed test code `222222` stays for development and test.

Locked-screen PTT (OD-08) and stale-session recovery (OD-13) remain open. Agora and Firebase stay off until the owner
configures their projects.

**Approved invite codes — OD-14 partially resolved on 2026-12-24.** Asked how a rider joins someone else's community, the owner chose "Invite code": a Leader or Co-leader shares a code and a rider who enters it joins as a Member at once, without an approval step. The answer approved the new invite table. Join requests, invite links, member removal, leaving, role changes and succession remain open. See [ADR-079](../01-architecture/architecture-decisions/ADR-079-community-invite-codes.md).

**Approved design-implementation recommendations — OD-19 partially resolved, OD-04/OD-18/OD-20 direction set on 2026-12-15.** Shown the per-page designs and the ten conflicts in the [design implementation plan](../05-development/design-implementation-plan.md#1-decisions-needed-before-the-affected-pages), the owner approved every recommendation (D1–D10):
- **D1** Montserrat replaces Inter as the app typeface.
- **D2** Keep username/password plus test OTP in the design's layout; phone/SMS OTP waits for an approved provider (OD-04).
- **D3** PTT stays tap-to-start/tap-to-stop and is labelled "Tap to stop".
- **D4** "Nearby Riders" shows live positions only inside an active ride.
- **D5** Dark mode is deferred; tokens are prepared for themes.
- **D6** Real role names replace "Admin".
- **D7** The triggering rider's "I'm safe" self-cancel is the target behaviour. It needs a backend rule and an ADR; until then the screen offers "Close" and only a Leader/Co-leader resolves.
- **D8** Discover, Share, community announcements and Saved Routes come in later phases; no calling the leader until phone sharing is decided.
- **D9** Direct (straight-line) distance comes first; turn-by-turn and ETA wait for OD-05.
- **D10** Onboarding pager dots stay pending until copy for two more slides is supplied; otherwise they are removed.

This approves direction, not providers, data retention or the open parts of OD-18.

**Approved PTT Member interruption — OD-13 partially resolved on 2026-11-24.** Asked whether a Leader or Co-leader should interrupt a speaking Member or wait, the owner answered “Interrupt the Member”. Peer priority, queue behavior, actual media handoff, stale-session liveness and device proof remain open. The internal control-slot implementation is recorded in [ADR-038](../01-architecture/architecture-decisions/ADR-038-member-speaker-preemption.md); it is not a deployed audio feature.

**Approved community eligibility — resolved on 2026-11-23.** The owner approved creation by any active, signed-in rider, who becomes the community's initial Leader. This replaces the earlier eligibility restriction and removes the need for a separate community-creation preview flag. Current identity/account checks still apply.

**Approved ride participation — OD-14/OD-21 partially resolved on 2026-11-23.** The owner selected community membership and roles. Every current community member may view its rides and explicitly join or leave an active ride. Ride roles inherit current community roles. Start/end remain community Leader/Co-leader operations. Tracking continues to require a separate opt-in. Invitation mechanisms, leadership succession, cancellation and reopening remain open.

**Approved decision — OD-01 resolved:** The product owner selected Expo/React Native and authorized changing Kotlin/Compose as the primary application direction. Retained native directions and their integration remain subject to further decisions; see [ADR-001](../01-architecture/architecture-decisions/ADR-001-client-stack.md).

**Approved decision — OD-02 resolved on 2026-11-11:** The owner selected TypeScript/NestJS as a modular monolith with PostgreSQL/PostGIS, Redis and WebSockets; see [ADR-002](../01-architecture/architecture-decisions/ADR-002-backend.md). Hosting, schema, capacity scenarios and implementation details remain open.

**Superseded development choice — OD-04 partially resolved on 2026-11-11:** The earlier Clerk development integration was replaced by the owner's 2026-11-30 correction. It is no longer the app's sign-up or login system.

**Approved development choice — OD-04 updated on 2026-11-30:** Use MongoDB `accounts` for name, username and password-hash registration/login, a fixed test OTP `222222`, and MongoDB sessions; retain PostgreSQL/PostGIS for app, ride and location data. The fixed OTP is disabled in production. Production identity, SMS delivery, recovery and migration of older accounts remain open.

**Approved decisions — OD-22–OD-24 resolved on 2026-11-11:** The owner confirmed the supplied master plan's approximate 100–500-user planning population, background/screen-off GPS subject to Android constraints, and legally required exceptions to the 30-day detailed-location retention rule. Population is not a concurrency or membership limit. Numeric capacity scenarios, Android implementation, the retention trigger, applicable legal obligations, and enforcement remain open under OD-09, OD-10, OD-16, OD-17 and OD-25.

**Approved starter permissions — OD-14 and OD-15 partially resolved on 2026-11-11:** The community creator becomes Leader; Leaders manage roles and membership; Leaders and Co-leaders manage rides and invitations; active ride participants can use chat/PTT, trigger SOS, and view each other's opted-in live location; Leaders and Co-leaders can resolve SOS. Other role assignments, historical access, and detailed lifecycle behavior remain open.

**Approved visual direction — OD-19 partially resolved on 2026-11-11:** The owner selected the helmet-and-road logo and Inter typography from the design-system reference. This does not change the approved PTT interaction, role vocabulary, or active-ride location boundary.

**Approved ride authority — OD-14/OD-21 partially resolved on2026-11-14:** Asked whether community or separately assigned ride leadership should control start/end, the owner answered “Community Leader/Co-leaders manage start and end”. Participation, tracking consent, other role assignments, cancellation/reopening, notifications and remaining route/lifecycle details are not resolved by that answer. See [ADR-026](../01-architecture/architecture-decisions/ADR-026-community-ride-lifecycle.md) for the narrow internal implementation direction in review.

The implemented workflow for these 2026-11-23 decisions is recorded in [ADR-028](../01-architecture/architecture-decisions/ADR-028-community-ride-workflows.md).

## Dependency on decisions

**Risk:** Unselected providers and architecture, unresolved permissions, retained-native integration, and unvalidated Android PTT can block later implementation or acceptance. No application, infrastructure, schema, or provider changes are authorized by resolving questions in this document alone.


## Account/profile decision package for review

OD-17 and OD-20 now have a [concrete contract draft](../02-database/account-profile-contract.md)
with recommendations R1–R4. OD-18 shared emergency records and OD-16 independent
location retention remain relevant dependencies. The draft does not resolve these
questions, approve new permissions or alter the binding product baseline.
