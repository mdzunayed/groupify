# Development review stack — updated 2026-11-30

The branches below remain **in review**, not phase acceptance. A fresh fetch found
main at `2d2e910`, a merge of the earlier P4 migration-readiness branch. The
later review stack remains separate. Each later head includes its earlier parent
increments; review ancestry before selecting a merge order.

| Order | Branch and implemented increment | Hosted evidence |
| --- | --- | --- |
| 1 | [p5-account-authorization-foundation](https://github.com/mdzunayed/groupify/tree/task/p5-account-authorization-foundation): current active account/link transaction | [43544483746](https://github.com/mdzunayed/groupify/actions/runs/43544483746), passed |
| 2 | [p5-explicit-account-provisioning](https://github.com/mdzunayed/groupify/tree/task/p5-explicit-account-provisioning): exact-identity concurrency/no-orphan creation | [43545283767](https://github.com/mdzunayed/groupify/actions/runs/43545283767), passed |
| 3 | [p6-community-creation-core](https://github.com/mdzunayed/groupify/tree/task/p6-community-creation-core): atomic community/initial Leader | [43546013578](https://github.com/mdzunayed/groupify/actions/runs/43546013578), passed |
| 4 | [p6-community-management-authorization](https://github.com/mdzunayed/groupify/tree/task/p6-community-management-authorization): approved current scoped capability matrix | [43546670446](https://github.com/mdzunayed/groupify/actions/runs/43546670446), passed |
| 5 | [p6-unicode-community-names](https://github.com/mdzunayed/groupify/tree/task/p6-unicode-community-names): malformed-surrogate no-write regression | [43547550557](https://github.com/mdzunayed/groupify/actions/runs/43547550557), passed |
| 6 | [p4-development-websocket-boundary](https://github.com/mdzunayed/groupify/tree/task/p4-development-websocket-boundary): opt-in diagnostic transport/current checks | [43549327062](https://github.com/mdzunayed/groupify/actions/runs/43549327062), passed |
| 7 | [p5-development-account-bootstrap-api](https://github.com/mdzunayed/groupify/tree/task/p5-development-account-bootstrap-api): explicit account HTTP bootstrap | [43550744719](https://github.com/mdzunayed/groupify/actions/runs/43550744719), passed |
| 8 | [p5-self-profile-text-api](https://github.com/mdzunayed/groupify/tree/task/p5-self-profile-text-api): own text/strong generation-version edits | [43554178500](https://github.com/mdzunayed/groupify/actions/runs/43554178500), passed |
| 9 | [p5-profile-client-flow](https://github.com/mdzunayed/groupify/tree/task/p5-profile-client-flow): explicit private editor/conflict reconciliation | [43556371997](https://github.com/mdzunayed/groupify/actions/runs/43556371997), passed |
| 10 | [p4-profile-conditional-read-contract](https://github.com/mdzunayed/groupify/tree/task/p4-profile-conditional-read-contract): bodyless304/current-state contract proof | [43556729335](https://github.com/mdzunayed/groupify/actions/runs/43556729335), passed |
| 11 | [p6-development-community-create-api](https://github.com/mdzunayed/groupify/tree/task/p6-development-community-create-api): default-off controlled preview, eligibility still open | [43557364235](https://github.com/mdzunayed/groupify/actions/runs/43557364235), passed |
| 12 | [p2-transitive-dependency-security](https://github.com/mdzunayed/groupify/tree/task/p2-transitive-dependency-security): scoped glob/minimatch fixes, residual low advisory | [43557766444](https://github.com/mdzunayed/groupify/actions/runs/43557766444), passed |
| 13 | [p2-expo58-patch-alignment](https://github.com/mdzunayed/groupify/tree/task/p2-expo58-patch-alignment): supported SDK58 update/CNG plugins | [43567907836](https://github.com/mdzunayed/groupify/actions/runs/43567907836), passed |
| 14 | [p5-safe-authentication-errors](https://github.com/mdzunayed/groupify/tree/task/p5-safe-authentication-errors): fixed failure text/redaction/guard regressions | [43568414536](https://github.com/mdzunayed/groupify/actions/runs/43568414536), passed |
| 15 | [p3-android-launch-identity](https://github.com/mdzunayed/groupify/tree/task/p3-android-launch-identity): approved vector PNG/native-resource integration | [43569325317](https://github.com/mdzunayed/groupify/actions/runs/43569325317), passed |
| 16 | [p3-auth-theme-token-integration](https://github.com/mdzunayed/groupify/tree/task/p3-auth-theme-token-integration): light intro/Inter feedback | [43570061472](https://github.com/mdzunayed/groupify/actions/runs/43570061472), passed |
| 17 | [p4-backend-container-artifact](https://github.com/mdzunayed/groupify/tree/task/p4-backend-container-artifact): pinned non-root image and actual-container CI check | [43571186540](https://github.com/mdzunayed/groupify/actions/runs/43571186540), passed |
| 18 | [p4-complete-empty-migration-cycle](https://github.com/mdzunayed/groupify/tree/task/p4-complete-empty-migration-cycle): guarded full empty-chain rollback/reapply | [43572289282](https://github.com/mdzunayed/groupify/actions/runs/43572289282), passed |
| 19 | [p4-container-store-readiness](https://github.com/mdzunayed/groupify/tree/task/p4-container-store-readiness): actual runtime image with owned PostGIS/Redis | [43573450197](https://github.com/mdzunayed/groupify/actions/runs/43573450197), passed including both actual-image readiness modes |
| 20 | [p7-ride-draft-creation-core](https://github.com/mdzunayed/groupify/tree/task/p7-ride-draft-creation-core): internal immediate/scheduled non-active creation | [43594874890](https://github.com/mdzunayed/groupify/actions/runs/43594874890), passed including72 real cases and both image modes |

| 21 | [p7-community-ride-lifecycle](https://github.com/mdzunayed/groupify/tree/task/p7-community-ride-lifecycle): owner-confirmed community start/end authority, internal serialized transitions | [43595486779](https://github.com/mdzunayed/groupify/actions/runs/43595486779), passed including80 real cases and both image modes |

| 22 | [p7-development-ride-commands](https://github.com/mdzunayed/groupify/tree/task/p7-development-ride-commands): strict scoped development create/start/end HTTP | Hosted87 real cases/image modes pending after push |
| 23 | [p7-ride-route-representation](https://github.com/mdzunayed/groupify/tree/task/p7-ride-route-representation): destination and ordered breakpoints | Local evidence in implementation status; hosted run unverified here |
| 24 | [p7-ride-workflows](https://github.com/mdzunayed/groupify/tree/task/p7-ride-workflows): creation, participation, lifecycle events and app workflow | Local evidence in implementation status; hosted run unverified here |
| 25 | [p8-map-route-foundation](https://github.com/mdzunayed/groupify/tree/task/p8-map-route-foundation): MapLibre waypoint preview without tiles | Temporary CNG and app checks; device unverified |
| 26 | [p9-tracking-consent-core](https://github.com/mdzunayed/groupify/tree/task/p9-tracking-consent-core): separate ride consent | 116 local real integration cases; hosted run unverified here |
| 27 | [p9-location-sample-foundation](https://github.com/mdzunayed/groupify/tree/task/p9-location-sample-foundation): guarded samples and manual purge | 119 local real integration cases; hosted run unverified here |
| 28 | [p9-foreground-sharing](https://github.com/mdzunayed/groupify/tree/task/p9-foreground-sharing): explicit Android foreground collection | Root app checks, temporary CNG and JS export; device unverified |
| 29 | [p9-live-location-read](https://github.com/mdzunayed/groupify/tree/task/p9-live-location-read): recent participant markers | 122 local real integration cases and app checks; device unverified |
| 30 | [p9-offline-location-queue](https://github.com/mdzunayed/groupify/tree/task/p9-offline-location-queue): encrypted pending queue and bounded retry | Root app checks, temporary CNG and JS export; device unverified |
| 31 | [p9-adaptive-foreground-gps](https://github.com/mdzunayed/groupify/tree/task/p9-adaptive-foreground-gps): moving/stationary native hints | Root app checks and JS export; device unverified |
| 32 | [p10-speaker-arbitration-core](https://github.com/mdzunayed/groupify/tree/task/p10-speaker-arbitration-core): internal fenced speaker slot | 126 local real integration cases, image smoke and app checks; hosted run unverified here |
| 33 | [p11-ride-text-messages-core](https://github.com/mdzunayed/groupify/tree/task/p11-ride-text-messages-core): internal ordered ride text and idempotent send | 131 local real integration cases, image smoke and app checks; hosted run unverified here |
| 34 | [p10-member-speaker-preemption](https://github.com/mdzunayed/groupify/tree/task/p10-member-speaker-preemption): owner-approved Member control-slot preemption | 135 local real integration cases, image smoke and app checks; hosted run unverified here |
| 35 | [p11-text-message-api](https://github.com/mdzunayed/groupify/tree/task/p11-text-message-api): scoped development text API and foreground rider view | 136 local real integration cases, image smoke, 72 rendered Router checks and Android JS export; hosted run unverified here |
| 36 | [p11-leader-announcements](https://github.com/mdzunayed/groupify/tree/task/p11-leader-announcements): current Leader announcement records and rider action | 137 local real integration cases, 15 migrations, image smoke, 74 rendered Router checks and Android JS export; hosted run unverified here |
| 37 | [p11-chat-receipt-core](https://github.com/mdzunayed/groupify/tree/task/p11-chat-receipt-core): internal intended-recipient snapshot and explicit delivery/read receipt state | 138 local real integration cases, 16 migrations, image smoke, 90 backend checks and root app checks; hosted run unverified here |
| 38 | [p11-chat-receipt-api](https://github.com/mdzunayed/groupify/tree/task/p11-chat-receipt-api): strict development recipient acknowledgement and sender counts | 139 local real integration cases, 16 migrations, image smoke, 90 backend checks and root lint/typecheck; hosted run unverified here |
| 39 | [p11-rider-receipt-flow](https://github.com/mdzunayed/groupify/tree/task/p11-rider-receipt-flow): foreground targeted delivery acknowledgement, manual read and sender counts | 140 local real integration cases, 16 migrations, image smoke, 78 rendered Router checks and Android JS export; hosted run unverified here |
| 40 | [p11-encrypted-chat-queue-core](https://github.com/mdzunayed/groupify/tree/task/p11-encrypted-chat-queue-core): scoped SQLCipher pending chat records and exact-key persistence | Root lint/typecheck, 26 Node app checks and 80 rendered Router checks; native device proof pending |
| 41 | [p11-durable-chat-retry](https://github.com/mdzunayed/groupify/tree/task/p11-durable-chat-retry): Android persist-before-send and restored exact-key retry | Root lint/typecheck, 26 Node app checks, 82 rendered Router checks and Android JS export; native device proof pending |
| 42 | [p11-multiple-pending-chat](https://github.com/mdzunayed/groupify/tree/task/p11-multiple-pending-chat): bounded later drafts behind oldest uncertain send | Root lint/typecheck, 26 Node app checks, 83 rendered Router checks and Android JS export; native device proof pending |
| 43 | [p11-foreground-chat-sync](https://github.com/mdzunayed/groupify/tree/task/p11-foreground-chat-sync): bounded foreground oldest-first replay and rejection stop | Root lint/typecheck, 26 Node app checks, 84 rendered Router checks and Android JS export; native device proof pending |
| 44 | [p5-mongodb-account-auth](https://github.com/mdzunayed/groupify/tree/task/p5-mongodb-account-auth): owner-directed MongoDB accounts, password login and fixed test OTP with PostGIS retained | 74 backend checks, 141 actual Mongo/PostGIS/Redis integration cases, production image checks in both store modes, 72 rendered Router checks and Android/web exports; physical device and production identity open |
| 45 | [p5-mongodb-auth-rate-limits](https://github.com/mdzunayed/groupify/tree/task/p5-mongodb-auth-rate-limits): shared fixed-window Mongo authentication counters and safe 429 UI | 74 backend checks, 142 actual Mongo/PostGIS/Redis integration cases, 73 rendered Router checks, root lint/typecheck and both production image modes; native device proof pending |
| 46 | [video-inspired-ride-ui](https://github.com/mdzunayed/groupify/tree/task/video-inspired-ride-ui): reference-based mobile hierarchy, motion and ride cards | Root lint/typecheck, 9 Node app checks, 73 Router checks, Android JS export and browser viewport previews; native device proof pending |
| 47 | [p12-emergency-ledger-core](https://github.com/mdzunayed/groupify/tree/task/p12-emergency-ledger-core): internal durable SOS state and manager resolution | 74 backend checks, 145 disposable integration cases, both production image modes, 17 migrations; no public alert route |
| 48 | [p12-emergency-recipients](https://github.com/mdzunayed/groupify/tree/task/p12-emergency-recipients): current eligible recipient intent snapshot at activation | 146 disposable integration cases, 18 migrations and both production image modes; no alert transport |
| 49 | [p12-emergency-location-link](https://github.com/mdzunayed/groupify/tree/task/p12-emergency-location-link): optional consented sample reference that clears on purge | 147 disposable integration cases, 19 migrations and both production image modes; no public alert route |
| 50 | [p13-participant-history](https://github.com/mdzunayed/groupify/tree/task/p13-participant-history): current-member history of completed rides the rider joined | 149 disposable integration cases, 19 migrations, both production image modes, 74 rendered Router checks and Android export; statistics and retention scheduling remain open |
| 51 | [p13-ride-statistics](https://github.com/mdzunayed/groupify/tree/task/p13-ride-statistics): complete joined-ride count, duration total and latest completion | 149 disposable integration cases, 19 migrations, both production image modes, 74 rendered Router checks and Android export; retention scheduling remains open |
| 52 | [p12-emergency-active-status](https://github.com/mdzunayed/groupify/tree/task/p12-emergency-active-status): active SOS status read for current ride participants and foreground view | 150 disposable integration cases, 19 migrations, both production image modes, 75 rendered Router checks and Android export; activation/alert transport still open |

The latest local suite has 9 Node app checks, 75 rendered Router checks, 74
backend checks and 150 actual MongoDB/PostGIS/Redis integration cases. The
production image passed both owned-store and unconfigured smoke checks, and
Android export passed on the history branch. Native device evidence and delivered OTP are
still open. Full per-task evidence and limits are in [implementation status](implementation-status.md)
and the preserving local workbook. The editable Drive folder and GitHub Actions
API remain blocked by this environment's proxy.

Current blockers include live identity/HTTPS, physical Android/audio proof,
mapping and media provider terms, background tracking design, profile media and
lifecycle, and production operations. No production deployment or purchases were
performed.
