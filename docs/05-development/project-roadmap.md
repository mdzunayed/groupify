# Project roadmap from the owner-supplied tracker

Source: `Groupify Project Tracker.xlsx` in the ZIP uploaded on 2026-11-23. This records planning tasks and acceptance text, not automatic approval of providers, purchases, policies, or product decisions. The [implementation status](implementation-status.md) and [decision register](../00-product/open-decisions.md) record newer evidence and owner replies.

## P7 — Ride creation and management

Acceptance: Authorized users can create, join, leave, start and end rides; inactive rides expose no active-ride capabilities.

- **T054** Implement immediate rides — Immediate ride flow
- **T055** Implement scheduled rides — Scheduled ride flow
- **T056** Implement destinations and breakpoints — Ride route data
- **T057** Implement participants and join/leave — Participant lifecycle
- **T058** Implement ride-level leadership — Ride permission behavior
- **T059** Implement start/end active-ride state — Active ride state
- **T060** Add ride lifecycle notifications — Lifecycle notifications

## P8 — Maps and route planning

Acceptance: Approved users can create/view routes; cached offline routes behave as documented; provider use is lawful and within the cost model.

- **T061** Implement map rendering — Map view
- **T062** Implement route creation — Route creation
- **T063** Integrate geocoding — Geocoding flow
- **T064** Implement breakpoints — Breakpoint management
- **T065** Implement caching — Cache behavior
- **T066** Implement offline route access — Offline route behavior
- **T067** Document attribution, limits and provider costs — Provider/license record

## P9 — GPS and live location tracking

Acceptance: Location shares only during active rides after opt-in; background/offline behavior passes device tests; retention/privacy checks pass.

- **T068** Implement location permissions — Permission flow
- **T069** Implement foreground service — Foreground tracking
- **T070** Implement background GPS — Background tracking
- **T071** Implement adaptive update policy — Adaptive GPS logic
- **T072** Implement local recording and last-known state — Offline recording
- **T073** Implement synchronization and retries — Sync behavior
- **T074** Implement shared live map — Live group map
- **T075** Show local/uploaded/remote location states — Location state UI
- **T076** Implement 30-day retention and cleanup — Retention job

## P10 — Walkie-talkie / PTT

Acceptance: All active members can speak one at a time; priority behaves as approved; no automatic timeout; stale sessions recover; locked-screen behavior is validated.

- **T077** Integrate selected audio transport — Audio transport
- **T078** Implement ride-scoped audio sessions — PTT session model
- **T079** Implement one-speaker arbitration — Speaker arbitration
- **T080** Implement Leader/Co-leader priority — Priority behavior
- **T081** Implement tap-to-start/tap-to-stop — Toggle interaction
- **T082** Implement active microphone indicators — PTT state UI
- **T083** Implement background and locked-screen operation — Background PTT
- **T084** Handle audio focus and interruptions — Interruption behavior
- **T085** Implement disconnect/session-termination recovery — Recovery evidence

## P11 — Group chat and notifications

Acceptance: Authorized members can send/receive; receipts are consistent after reconnection; offline queue is tested; essential communication remains free.

- **T086** Implement text messages — Text chat
- **T087** Implement delivery/read status — Receipt behavior
- **T088** Implement leader announcements — Announcement flow
- **T089** Implement offline message queue — Offline queue
- **T090** Implement synchronization and ordering — Message sync
- **T091** Integrate WebSocket events and FCM push — Realtime/push
- **T092** Test duplicate and retry handling — Messaging evidence

## P12 — Emergency SOS

Acceptance: SOS reaches authorized active members with best available location, stays visible until resolved, records history and enforces resolution authorization.

- **T093** Implement SOS confirmation flow — SOS activation
- **T094** Alert active ride members — SOS delivery
- **T095** Attach live/last-known location — SOS location
- **T096** Show emergency status — Emergency status UI
- **T097** Implement Leader/Co-leader resolution — Resolution behavior
- **T098** Persist emergency history — SOS history
- **T099** Test offline/poor-network failure modes — SOS failure evidence

## P13 — Ride completion and history

Acceptance: Authorized participants access completed history; detailed location follows 30-day rule; cleanup respects legal retention requirements.

- **T100** Implement end-ride transition — Ride completion
- **T101** Persist completed ride records — Ride records
- **T102** Implement participant history — History view
- **T103** Implement route summary and duration — Ride summary
- **T104** Implement basic ride statistics — Basic stats
- **T105** Implement retention cleanup jobs — Cleanup evidence
- **T106** Test authorized history access — History access evidence

## P14 — Freemium and subscriptions

Acceptance: Entitlements are enforced server-side; expiry/restore work; SOS, essential communication and basic navigation remain free; unresolved limits stay visible.

- **T107** Define free/premium feature matrix — Entitlement matrix
- **T108** Build entitlement service — Entitlement service
- **T109** Integrate subscription billing — Billing flow
- **T110** Validate subscriptions server-side — Server validation
- **T111** Handle expired/cancelled subscriptions — Subscription lifecycle
- **T112** Implement restore purchases — Restore flow
- **T113** Test unauthorized premium access — Entitlement security

## P15 — Security, reliability and performance

Acceptance: Critical release blockers are fixed or accepted; privacy, recovery, backup and reliability evidence is complete.

- **T114** Audit authentication and authorization — Auth audit
- **T115** Audit location privacy and retention — Privacy audit
- **T116** Run API security testing — API security evidence
- **T117** Test database backup and restore — Backup evidence
- **T118** Test offline and poor-network behavior — Connectivity evidence
- **T119** Run PTT interruption tests — PTT reliability evidence
- **T120** Run GPS battery tests — Battery evidence
- **T121** Run load/stress tests — Performance evidence
- **T122** Review Android compatibility, crash and performance — Device/performance report

## P16 — Pilot and deployment

Acceptance: Production is verified, monitoring/backups operate, rollback is understood, pilot feedback is recorded and release criteria are accepted.

- **T123** Prepare staging environment — Staging
- **T124** Prepare production environment — Production
- **T125** Configure monitoring — Monitoring
- **T126** Verify backups — Backup operation
- **T127** Run internal testing — Internal test report
- **T128** Run closed testing — Closed test report
- **T129** Run open testing and Play Store release — Release
- **T130** Document runbooks, rollback and incident handling — Operations runbooks
