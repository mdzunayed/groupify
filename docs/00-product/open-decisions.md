# Open decisions

Every question in the tables is an **Open question**. None is an approved product requirement, provider selection, or permission. Research can compare candidates, but approved decisions must be recorded before downstream implementation depends on them; architectural decisions require an ADR. Resolve the repository conflicts without changing an approved technology or product direction unless the product owner explicitly authorizes the change.

## Technology and repository alignment

| ID | Open question |
| --- | --- |
| OD-03 | Which hosting provider is approved, and can it satisfy the infrastructure planning allowance? The shape was approved on 2026-12-19: one server in Singapore running the backend, Redis and PostGIS in Docker, with MongoDB on Atlas's free tier or the same server. No provider is chosen and nothing is provisioned. |
| OD-04 | Which production OTP/SMS provider and delivery arrangement are approved? MongoDB account login with fixed test OTP `222222` is approved for development/test only, and phone sign-in through a provider-neutral sender was approved on 2026-12-19, and on the same day the owner chose a Bangladesh bulk SMS aggregator registered with BTRC over Twilio, without naming a company; the [authentication guide](../authentication.md) does not establish production delivery or phone ownership. |
| OD-05 | Which map rendering, tile, routing, and geocoding providers are approved, including licensing, usage limits, and cost? Geoapify's free plan serves tiles, place search, road routes and, since 2026-12-19, turn-by-turn directions and ETA ([ADR-086](../01-architecture/architecture-decisions/ADR-086-directions-and-eta.md)); a paid plan and its limits remain open. |
| OD-06 | LiveKit was approved on 2026-12-19, starting on LiveKit Cloud's free tier with the option to self-host. Not built: it needs the owner to create a LiveKit project and give the backend its server key. Exact limits and any paid plan remain open. |
| OD-07 | What exact dependency versions will be approved for the selected implementation? |
| OD-08 | Locked-screen PTT will use an Android foreground service of the microphone type, approved 2026-12-19, and be validated on real phones common in Bangladesh. Which 2–3 phones is not decided. |

## Product and operational decisions

| ID | Open question |
| --- | --- |
| OD-09 | What are the maximum community and ride memberships? |
| OD-10 | What thresholds and conditions control adaptive GPS updates? |
| OD-11 | What are subscription prices and feature limits, and what is the final free/premium feature matrix? SOS, essential communication, and basic navigation remain free. |
| OD-12 | How are offline synchronization conflicts detected and resolved, including delayed location data? |
| OD-13 | How do Leader/Co-leader peers interact, is there a waiting queue, and how are stale or disconnected speaking sessions recovered without an automatic speaking-duration timeout? The owner approved interrupting a Member. |
| OD-14 | How are community and ride membership, other leadership assignments, role changes, succession, and invitations handled? Community Leader/Co-leader start/end authority was confirmed2026-11-14; open joining of public communities, leaving, removal and 7-day invite codes were approved on 2026-12-19 ([ADR-085](../01-architecture/architecture-decisions/ADR-085-leave-remove-invite.md)); handing over leadership and other role changes, request-to-join and join limits remain open. |
| OD-15 | Which roles can make ride announcements beyond the approved Leader capability (community announcements were decided on 2026-12-19) or resolve emergencies beyond the approved Leader and Co-leader capabilities? What are the access boundaries for historical locations? Active ride participants may use chat, trigger SOS, and view opted-in live locations. |
| OD-16 | What event starts the 30-day detailed-location retention period? How are local copies, last-known location, already recorded data, and delayed synchronization handled, including after a member leaves or a ride ends, while preserving the approved active-ride sharing boundary? |
| OD-17 | How does account recovery work, what data must be retained for legal reasons, and how do deletion and recovery affect shared community, ride, and emergency records? |
| OD-18 | **Partially resolved 2026-11-30:** send SOS with location marked unavailable when neither live nor last-known location exists. Emergency-history retention duration and what “Cancel SOS” means relative to resolution remain open. Offline SOS is queued for automatic retry with delivery unconfirmed; exact retry windows and expiry remain open. |
| OD-19 | Which remaining design details are approved, including the reference's “Admin” label, dark mode, and any interpretation of “Nearby riders” that would breach the active-ride location boundary? The reference's PTT “Release to stop” conflicts with the approved tap-again interaction. The owner selected the helmet-and-road logo and Inter typography. |
| OD-20 | What are the approved profile details, OTP interaction parameters, and country-code defaults? Existing screen behavior does not by itself approve them. |
| OD-21 | What are the remaining ride lifecycle, route/breakpoint, and basic-navigation behaviors beyond approved community Leader/Co-leader start/end authority? |
| OD-25 | What Expo-native boundary will retain Room, Coroutines, Flow and the Kotlin direction, and what Material 3 implementation and Android device range will be approved? |
| OD-26 | What support and incident responsibilities and evidence are required for the eventual deployment? On 2026-12-19 the owner approved Sentry's free tier for crash reports, an uptime check, a daily database backup to object storage with one restore test before launch, and the owner holding the Play Store account and publishing releases. None is set up yet; targets are not set. |
| OD-27 | Is the prepared GitHub Actions workflow and its branch-protection use approved for the observed GitHub repository? Hosted run [43541591598](https://github.com/mdzunayed/groupify/actions/runs/43541591598) passed at `7aaf588`; this evidence does not approve branch-protection settings or accept a phase. |

## Resolved decisions

**Approved recommendations for the remaining waiting features — OD-03, OD-04, OD-05, OD-06, OD-08, OD-14, OD-19 (D5), D10 and OD-26 resolved or directed on 2026-12-19.** Shown one recommendation for each feature waiting on a decision, the owner answered "go":

- **OD-06 / OD-08 push-to-talk voice:** LiveKit, starting on its hosted free tier, with self-hosting possible later. Agora was the paid alternative. Locked-screen use is an Android microphone foreground service, tested on real phones common in Bangladesh. Not built yet; it waits on a LiveKit project the owner creates and on naming the test phones.
- **OD-05 directions and ETA:** Geoapify, already the map provider, also gives turn-by-turn directions and travel time. ETA is shown as an estimate. Built in review as [ADR-086](../01-architecture/architecture-decisions/ADR-086-directions-and-eta.md).
- **OD-14 membership:** any member but a Leader may leave (a Leader hands over first, which is not built, so a Leader cannot leave yet). Leaders remove Co-leaders and Members, and Co-leaders remove Members. Leaders and Co-leaders make invite links that expire after 7 days, and Share sends them. Request-to-join and member limits wait. Built in review as [ADR-085](../01-architecture/architecture-decisions/ADR-085-leave-remove-invite.md); without a web domain, the "link" is an invite code.
- **OD-04 SMS:** a Bangladesh bulk SMS aggregator registered with BTRC, not Twilio. The owner picks the company and signs its contract; nothing is chosen yet.
- **D10 onboarding:** the two slides' copy was approved as drafted: "Stay together. Stay safe." and "Talk to your crew." Built.
- **D5 dark mode:** stays deferred until after launch.
- **OD-03 / OD-26 operations:** one server in Singapore running the backend, Redis and PostGIS in Docker, with MongoDB on Atlas's free tier or the same server; Sentry's free tier and an uptime check; a daily database backup to object storage with one restore test before launch; the owner holds the Play Store account and publishes releases. No provider or account is set up.

**Approved phone sign-in — OD-04 partially resolved on 2026-12-19.** Asked about the phone/SMS OTP row (B13) in the [design implementation plan](../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need) ("Phone/SMS login code, OD-04"), the owner answered "go for it". Asked to choose a provider, the owner chose a provider-neutral sender for now, so no paid SMS service is selected. Asked whether phone sign-in replaces username and password, the owner chose to keep both. A new number makes an account without a password, which signs in, closes and recovers with codes to its phone. A username account can add a phone number. Development servers send no SMS and accept 222222. The SMS provider, Bangladesh sender registration, rates and fallback remain open, and so do the OTP parameters and country-code defaults (OD-20). The implementation is in review as [ADR-084](../01-architecture/architecture-decisions/ADR-084-phone-sign-in.md).

**Approved public communities — OD-14 partially resolved on 2026-12-19.** Asked about B10 in the [design implementation plan](../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need) ("Discover and join public communities"), the owner answered "go for it". A community is private unless its Leader makes it public. Any active rider can find a public community on Discover and join it as a Member; a private community is not listed and cannot be joined that way. Only the Leader changes visibility, because Leaders manage membership. Making a community private again keeps every member. Leaving a community, removing members, invitations to private communities, request-to-join and join limits are not decided. The implementation is in review as [ADR-083](../01-architecture/architecture-decisions/ADR-083-public-communities.md).

**Approved community announcements — OD-15 partially resolved on 2026-12-19.** Asked about B7 in the [design implementation plan](../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need) ("Leader/Co-leader post, members read"), the owner answered "go for it". Leaders and Co-leaders post community announcements; every current member reads them; Members do not post. Editing or removing an announcement, push notifications and read status are not decided. Ride-chat announcements stay Leader-only ([ADR-040](../01-architecture/architecture-decisions/ADR-040-leader-ride-announcements.md)). The implementation is in review as [ADR-081](../01-architecture/architecture-decisions/ADR-081-community-announcements.md).

**Approved design-implementation recommendations — OD-19 partially resolved, OD-04/OD-18/OD-20 direction set on 2026-12-15.** Shown the per-page designs and the ten conflicts in the [design implementation plan](../05-development/design-implementation-plan.md#1-decisions-needed-before-the-affected-pages), the owner approved every recommendation (D1–D10):
- **D1** Montserrat replaces Inter as the app typeface.
- **D2** Keep username/password plus test OTP in the design's layout; phone/SMS OTP waits for an approved provider (OD-04).
- **D3** PTT stays tap-to-start/tap-to-stop and is labelled "Tap to stop".
- **D4** "Nearby Riders" shows live positions only inside an active ride.
- **D5** Dark mode is deferred; tokens are prepared for themes.
- **D6** Real role names replace "Admin".
- **D7** The triggering rider's "I'm safe" self-cancel is the target behaviour. It needs a backend rule and an ADR; until then the screen offers "Close" and only a Leader/Co-leader resolves. The rule is now in review as [ADR-079](../01-architecture/architecture-decisions/ADR-079-sos-self-resolve.md).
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
