# Architecture decision index

Records labeled **Proposed** are recommendations for evaluation, not selections or permission to implement. **Approved** records reflect explicit product-owner decisions. Assumptions and unresolved questions retain their own labels inside records. No date, owner, provider contract, pricing, dependency version, capacity target, or permission is implied.

| Record | Status | Decision area |
| --- | --- | --- |
| [ADR-001](ADR-001-client-stack.md) | Superseded by ADR-066 | Expo/React Native application direction and retained native directions; the owner chose Flutter on 2026-12-15 |
| [ADR-002](ADR-002-backend.md) | Approved | TypeScript/NestJS modular-monolith direction |
| [ADR-003](ADR-003-hosting.md) | Proposed | Hosting and deployment topology |
| [ADR-004](ADR-004-otp-identity.md) | Partially approved | Clerk for development; production OTP and identity remain open |
| [ADR-005](ADR-005-mapping.md) | Proposed; tiles chosen in ADR-067 | Map rendering, tiles, routing and geocoding |
| [ADR-006](ADR-006-ptt-transport.md) | Proposed | Native PTT media transport |
| [ADR-007](ADR-007-versions.md) | Proposed | Dependency and platform version evaluation |
| [ADR-008](ADR-008-capacity.md) | Proposed | Capacity and scaling assumptions |
| [ADR-009](ADR-009-gps-sampling.md) | Proposed | Adaptive GPS sampling and accuracy |
| [ADR-010](ADR-010-subscriptions.md) | Proposed | Subscriptions and entitlements |
| [ADR-011](ADR-011-offline-sync.md) | Proposed | Offline synchronization and conflicts |
| [ADR-012](ADR-012-ptt-arbitration.md) | Proposed | PTT priority, interruption and lock recovery |
| [ADR-013](ADR-013-native-integration.md) | Proposed | Retained Room/Coroutines/Flow integration |
| [ADR-014](ADR-014-realtime-notifications.md) | Proposed | Chat, real-time events and FCM notification boundary |
| [ADR-015](ADR-015-security-retention.md) | Proposed | Security, retention and deletion enforcement |
| [ADR-016](ADR-016-operations-testing.md) | Proposed | Operations, environments, testing and release |
| [ADR-017](ADR-017-ci.md) | Proposed | GitHub-hosted repository CI checks |
| [ADR-018](ADR-018-development-identity-verification.md) | In review | Development external-identity verification, without product authorization |
| [ADR-019](ADR-019-account-profile-lifecycle-contract.md) | Proposed | Account/profile ownership and lifecycle review contract |
| [ADR-020](ADR-020-development-session-status.md) | In review | Current development provider-session status without product authorization |
| [ADR-021](ADR-021-account-authorization-transaction.md) | In review | Internal account mapping/status and protected SQL transaction |
| [ADR-022](ADR-022-community-creation-transaction.md) | In review | Atomic internal community creation and initial Leader membership |
| [ADR-023](ADR-023-development-websocket-boundary.md) | In review | Opt-in pre-upgrade/account-checked development WebSocket probe |
| [ADR-024](ADR-024-self-profile-text.md) | In review | Active-self development profile text and identity-bound write preconditions |
| [ADR-025](ADR-025-internal-ride-draft-creation.md) | In review | Internal immediate/scheduled drafts under current community ride-management authority |
| [ADR-026](ADR-026-community-ride-lifecycle.md) | In review | Owner-confirmed community start/end authority and internal serialized transitions |
| [ADR-027](ADR-027-ride-route-representation.md) | In review | Internal draft destination and ordered breakpoints with revision checks |
| [ADR-028](ADR-028-community-ride-workflows.md) | In review | Owner-approved community ride workflows, inherited roles and durable lifecycle events |
| [ADR-029](ADR-029-map-renderer-foundation.md) | In review | MapLibre Android waypoint renderer without a selected tile or routing provider |
| [ADR-030](ADR-030-ride-location-consent-boundary.md) | In review | Separate ride location consent and transactional revocation boundary |
| [ADR-031](ADR-031-development-location-sample-ingestion.md) | In review | Scoped development location samples and bounded 30-day purge command |
| [ADR-032](ADR-032-foreground-ride-location-sharing.md) | In review | Explicit Android foreground permission, collection and upload state |
| [ADR-033](ADR-033-ride-scoped-last-known-locations.md) | In review | Current participant read of recent consented rider points |
| [ADR-034](ADR-034-encrypted-foreground-location-queue.md) | In review | Encrypted Android pending samples and bounded foreground retry |
| [ADR-035](ADR-035-adaptive-foreground-location-policy.md) | In review | Bounded moving and stationary foreground GPS hints |
| [ADR-036](ADR-036-internal-ride-speaker-slot.md) | In review | Internal ride speaker slot, fencing and transactional release |
| [ADR-037](ADR-037-internal-ride-text-ledger.md) | In review | Internal ordered active-ride text and idempotent send receipts |
| [ADR-038](ADR-038-member-speaker-preemption.md) | In review | Owner-approved Member interruption in the internal PTT control slot |
| [ADR-039](ADR-039-development-ride-chat-flow.md) | In review | Scoped development ride text HTTP and foreground chat view |
| [ADR-040](ADR-040-leader-ride-announcements.md) | In review | Current Leader announcement records in the shared ride ledger |
| [ADR-041](ADR-041-internal-chat-recipient-receipts.md) | In review | Explicit per-recipient delivery and read state in the internal ride ledger |
| [ADR-042](ADR-042-development-chat-receipt-api.md) | In review | Scoped development acknowledgement and sender aggregate HTTP routes |
| [ADR-043](ADR-043-rider-chat-receipt-flow.md) | In review | Foreground client delivery acknowledgement and explicit read action |
| [ADR-044](ADR-044-encrypted-chat-queue-core.md) | In review | SQLCipher Android pending chat records bound to exact retry intent |
| [ADR-045](ADR-045-mongodb-development-accounts.md) | Owner-directed, in review | MongoDB development accounts, fixed test OTP and retained PostGIS app data |
| [ADR-045](ADR-045-durable-chat-retry.md) | In review | Persist-before-send Android chat draft and exact retry after restart |
| [ADR-046](ADR-046-multiple-pending-chat-drafts.md) | In review | Bounded multiple Android drafts behind the oldest uncertain send |
| [ADR-047](ADR-047-foreground-chat-replay.md) | In review | Bounded automatic oldest-first retry while chat is open and foregrounded |
| [ADR-048](ADR-048-internal-sos-ledger.md) | In review | Internal idempotent emergency history and current-manager resolution boundary |
| [ADR-049](ADR-049-sos-recipient-intent.md) | In review | Atomic intended-recipient snapshot without a delivery claim |
| [ADR-050](ADR-050-sos-location-reference.md) | In review | Optional SOS reference to a consented sample that clears on detailed-location purge |
| [ADR-051](ADR-051-participant-ride-history.md) | In review | Current-member completed history of explicitly joined rides, with saved route summary and duration |
| [ADR-052](ADR-052-participant-ride-statistics.md) | In review | Exact count and stored wall-clock duration across the rider's joined completed rides |
| [ADR-053](ADR-053-active-sos-status-read.md) | In review | Active SOS status visibility for current ride participants without an alert delivery claim |
| [ADR-054](ADR-054-sos-status-last-known-point.md) | In review | Current-consent last-known point or explicit unavailable marker in active SOS status |
| [ADR-055](ADR-055-sos-resolution-http.md) | In review | Current Leader/Co-leader idempotent HTTP resolution and confirmed foreground control |
| [ADR-056](ADR-056-sos-foreground-acknowledgement.md) | In review | Bounded recipient-only foreground app acknowledgement without a read or push-delivery claim |
| [ADR-057](ADR-057-sos-activation-http.md) | In review | Development SOS activation receipt with delivery explicitly unconfirmed |
| [ADR-058](ADR-058-android-sos-queue.md) | In review | Android encrypted persist-before-send SOS queue with foreground exact-key retry |
| [ADR-059](ADR-059-completed-sos-history.md) | In review | Joined-rider access to paged completed-ride SOS history without location or delivery data |
| [ADR-060](ADR-060-sos-foreground-receipt-summary.md) | In review | Triggerer-only aggregate foreground SOS app acknowledgement counts |
| [ADR-061](ADR-061-ride-title-and-type.md) | In review | Optional normalized ride title and motorcycle/bicycle type stored with the draft and part of the keyed creation intention |
| [ADR-062](ADR-062-flutter-sos-flow.md) | In review | Flutter SOS: encrypted persist-before-send key (memory only on the web preview), confirmed-status SOS screen, live ride SOS banner and resolution |
| [ADR-063](ADR-063-ptt-floor-control-http.md) | In review | Push-to-talk floor control over HTTP without voice: who has the floor, claim and release; Flutter PTT screen as a development preview |
| [ADR-064](ADR-064-flutter-location-outage-and-battery.md) | In review | Flutter location sharing: encrypted persist-before-send rows, a 5-minute paused retry during an outage before sharing carries on, and the battery-saving watch profile |
| [ADR-065](ADR-065-flutter-chat-drafts.md) | In review | Flutter ride chat: encrypted persist-before-send messages sent oldest first, bounded foreground retry, refused messages held for the rider, deleted when the ride closes |
| [ADR-066](ADR-066-remove-expo-app.md) | In review | The Flutter app replaces the Expo app: Expo code removed after the Flutter app covered it, brand icons and launch screen moved to Flutter, CI runs Flutter checks |
| [ADR-067](ADR-067-geoapify-map-tiles.md) | In review | Map tiles from Geoapify's free plan, chosen by the owner: light planning map, dark live ride map, `@2x` tiles, the app's own key from the build settings, credits that fold into an (i) button |
| [ADR-068](ADR-068-geoapify-place-search.md) | In review | Place search in the route planner with Geoapify's autocomplete: Bangladesh only, after three characters and a pause, the app's map key; a picked place names the stop (ADR-069) |
| [ADR-069](ADR-069-route-stop-names.md) | In review | Optional stop names on the saved route, approved by the owner: the ride title rule, checked the same way in the database, shown in the planner, Ride Details and the live ride |
| [ADR-070](ADR-070-road-routes.md) | In review | Road routes, approved by the owner: the leader's phone asks Geoapify for the road between consecutive stops and saves it with the route; drawn and measured in the planner, Ride Details and the live map |
| [ADR-071](ADR-071-live-road-distances.md) | In review | Live ride distances along the saved road: the next stop and Remaining from the closest point on the road, the rider's direction for a road that passes twice, labelled straight lines more than 250 m off it |
| [ADR-072](ADR-072-rider-and-member-counts.md) | In review | Rider counts on rides (riders on an active ride now, everyone who joined a completed one) and member counts on communities, from existing rows, shown where the designs show them |
| [ADR-073](ADR-073-member-names.md) | In review | Riders' names and pictures shown to the rest of their community: a member list, member pictures and ride participant lists, used on the community page, Ride Details, the live ride, chat and push-to-talk |
| [ADR-074](ADR-074-ride-leader-label.md) | In review | The rider who planned a ride is shown as its Ride Leader on Ride Details, as the owner chose; a label only, with no new permission |
| [ADR-075](ADR-075-community-description.md) | In review | An optional community description, approved by the owner: a new column that Leaders and Co-leaders write and members read under the community name |
| [ADR-076](ADR-076-ride-going.md) | In review | "Going" on planned rides, chosen by the owner: a new table of members going to a ride that has not started, counted and listed on Home, Rides and Ride Details; cleared when the ride starts |
| [ADR-077](ADR-077-ride-distance.md) | In review | Recorded ride distance, chosen by the owner: each rider's distance measured from their shared points as the ride ends and kept with the ride, shown on Profile and past rides |
| [ADR-078](ADR-078-saved-routes.md) | In review | Saved routes: a rider keeps a route's stops and road under a name, sees them in Profile and plans a later ride on one |
| [ADR-079](ADR-079-community-invite-codes.md) | In review | Community invite codes, chosen by the owner: Leaders and Co-leaders share an eight-character code that works for seven days, and a rider who enters it joins as a Member |
| [ADR-080](ADR-080-android-background-location.md) | In review | Location sharing carries on in the background and with the screen off on Android, in a location foreground service with a notification and without background location permission |
| [ADR-081](ADR-081-offline-routes.md) | In review | Offline routes, chosen by the owner: Ride Details and the live ride show the last ride and route kept on the phone without a connection, and map tiles already shown are kept for 30 days |
| [ADR-082](ADR-082-ride-signals-websocket.md) | In review | Ride change hints over WebSocket, chosen by the owner: `/v1/events` tells subscribed participants that chat, positions, SOS, the floor or the ride changed, and the app refetches at once and polls less |
| [ADR-083](ADR-083-fcm-push-notifications.md) | In review | Notifications through Firebase Cloud Messaging, chosen by the owner: a new `push_devices` table, and SOS, ride-start and chat notifications while the app is closed, off until the Firebase project is configured |
| [ADR-084](ADR-084-agora-ptt-voice.md) | In review | Push-to-talk voice over Agora, chosen by the owner (OD-06): riders on the PTT screen hear the floor holder, and only the holder's session gets a 30-second right to publish, off until the Agora project is configured |

The [system architecture](../system-architecture.md), [flows](../flows-and-security.md), [operations](../operations-and-testing.md), and [research/cost model](../research-cost-capacity.md) use these records as their decision register. The owner requested work through the roadmap on separate phase branches for review; that request does not itself approve the proposed decisions.
