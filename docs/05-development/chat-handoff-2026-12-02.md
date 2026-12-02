# Groupify project handoff — 2026-12-02

> This handoff captured the state before the later Phase 5 work on the same
> date. Use [current Phase 5 status](phase5-completion.md) and the newest
> [implementation status](implementation-status.md) for deletion, photo and
> retention evidence. The historical details below are retained for context.

Use this document to resume the project in a new chat. It describes repository evidence, not product-owner phase acceptance or a deployed release. The current focus is **Phase 5: authentication, rider profiles, and account lifecycle**. Phase 5 is **not complete**.

## Repository state at handoff

- Repository: `mdzunayed/groupify`; local workspace: `/workspace/groupify`.
- Current branch: `task/p5-retention-policy-contract`, based on commit `5f0fb98` (`Expose opt-in development account lifecycle flow`). `main` has **not** been established as containing the review branch stack; inspect the branch index before merging or replacing work.
- The retention-policy-contract changes were **uncommitted** when this handoff was prepared. Preserve and inspect `git status --short --branch` and `git diff` before making further changes. They include a new migration, internal deletion-intent transaction, recovery job cancellation, focused integration cases, and policy/status documentation. This is work in progress, not completed erasure.
- The latest committed lifecycle branches are `task/p5-expired-recovery-settlement` (`3bf6273`), `task/p5-expired-recovery-job` (`ab89786`), `task/p5-deactivation-reconciliation` (`9aa4251`), and `task/p5-development-lifecycle-api` (`5f0fb98`). See the [review branch index](review-branches.md) for the wider branch stack.

## Product decisions already made

- Use MongoDB for accounts and username/password login; retain PostgreSQL/PostGIS for app, ride, and location data. Clerk is removed from runtime.
- Keep development OTP **`222222`** for now. It is a test code, not proof of production OTP delivery.
- Development deactivation and recovery require the account password plus a fresh, purpose-bound OTP challenge. Recovery must finish strictly before the original server-timed 720-hour deadline; retries cannot extend it.
- Any active signed-in rider may create a community and become its Leader. Current community membership and roles govern ride participation. A Leader or Co-leader may interrupt a Member speaking in PTT.
- SOS may be sent with location explicitly unavailable. Offline SOS is queued for retry and must show delivery as unconfirmed until the server records it.
- The owner approved the category-specific **product** deletion schedule for Bangladesh and asked for erasure implementation. The [retention policy](../00-product/bangladesh-retention-proposal.md) includes shared rides, chat, SOS, leadership succession, legal holds, media, queues, and backups. Official Bangladesh legal validation remains required before production enforcement. Approval of a product period does not establish a statutory period.

## Implemented and evidenced

MongoDB registration/login, fixed-OTP verification, hashed expiring bearer sessions, logout, and own text-profile editing have backend and app flows. A browser flow verified registration, OTP, login, and profile save. A local Windows web fix exists for loopback API access; see [Windows local web setup](windows-local-web.md).

The latest **committed** Phase 5 branch exposes default-off development/test deactivation and recovery HTTP/app flows. The account stays blocked during interrupted MongoDB/PostgreSQL transitions; recovery and deactivation have bounded reconciliation commands. Recovery revokes old sessions and requires a new sign-in. The profile UI says deactivation retains data; the API does not claim deletion. The opt-in flags are `GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED` and `EXPO_PUBLIC_GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED`, both default off. The committed branch recorded 74 backend checks, 162 disposable integration cases, a 23-migration rollback/reapply cycle, configured production-container smoke, root lint/typecheck, 11 app Node checks, 87 Router checks, and Android JavaScript export. Those results **do not validate the current uncommitted erasure-control changes**.

The current working changes add `backend/migrations/1796110800000_account_erasure_controls.cjs` for cycle-bound jobs and scoped, expiring legal holds. `AccountLifecycleStore.beginDeactivation(identity, true)` creates a pending job in the same SQL transaction as deletion intent; ordinary deactivation creates no job. Matching successful recovery paths remove the job. `AccountLifecycleCoordinator.confirmDeletionRequest` is internal only. There is no public delete route or erasure worker. See the [erasure-control design](../02-database/account-erasure-controls.md). A prior disposable run passed 163 integration cases and a 24-migration cycle **before the final store changes and second integration case were added**; rerun checks before treating this branch as verified.

## Phase snapshot

| Phase | Current position |
| --- | --- |
| P0–P4 | Product/architecture/foundation/design/backend slices exist and remain in review or in progress. No release acceptance. |
| **P5** | **Current focus, incomplete.** Development authentication and lifecycle flows exist; erasure, media, production identity and device evidence remain. |
| P6 | Community creation and own-community discovery exist; invitations, role/membership mutation, succession and audit remain. |
| P7 | Ride creation, membership, start/end, routes and lifecycle feed have implemented slices in review; acceptance and device/provider proof remain. |
| P8–P13 | Partial map, foreground location, PTT control, chat, SOS and history slices exist. Key provider, background, audio, delivery, retention and device work remains. |
| P14–P16 | Subscriptions, full security/reliability proof, pilot and release have not started. |

The detailed [implementation status](implementation-status.md) and [tracker-derived roadmap](project-roadmap.md) give the phase and task breakdown. Some older summary rows and historical entries describe the state *before* the latest Phase 5 increments; use the dated latest-task entries and this handoff when they differ.

## Next work, in order

1. **Secure the current work.** Inspect `git status`, the migration and lifecycle diff, and the new tests. Verify that deletion intent and recovery cancellation are correct under retries and concurrent account operations. Run the relevant build, lint/typecheck, and disposable MongoDB/PostGIS integration and migration cycle. Then commit/publish this branch as reviewable work, recording exact evidence. Do not call its schema an erasure implementation.
2. **Finish Phase 5 erasure.** Expose an explicit deletion request using fresh password/test-OTP proof, with wording that distinguishes inactive/pending from erased. Implement an idempotent, scheduled worker with row-locked hold checks and retry receipts. Apply the approved rules across MongoDB account/session data, PostGIS profile/location/community/ride/chat/SOS records, profile photos and variants, device queues, logs, provider copies and encrypted backups. Preserve other riders' shared data according to policy, remove the departing rider's identity, implement deterministic leadership/open-ride handling, and test restore suppression so deleted accounts cannot reappear. Validate the policy against current Bangladesh law before production erasure is enabled.
3. **Finish the remaining Phase 5 product proof.** Add profile-picture upload, access control, variants and deletion; schedule and monitor lifecycle reconciliation and erasure jobs; exercise the strict 720-hour boundary and security races; and validate login, deactivation/recovery, media and storage behavior on a physical Android device. Keep OTP `222222` in development as requested, while documenting the production OTP/provider and migration gap. Phase 5 acceptance must wait for this evidence.
4. **Continue the roadmap after Phase 5.** Close P6 membership/roles/succession, then complete and accept P7–P13 against the [tracker-derived tasks](project-roadmap.md), followed by P14 subscriptions, P15 security/reliability/performance, and P16 pilot/deployment. Work through dependencies and record evidence rather than inferring phase completion from an implementation branch.

## Environment and verification notes

- The app uses Expo SDK 58 and Node 26.13.0. Read `AGENTS.md` before Expo/React Native changes; it requires matching Expo docs and `llms.txt` for API work, plus lint/typecheck before completion.
- Backend scripts are in `backend/package.json`; disposable integration uses `npm run test:integration:docker` from `backend`. Avoid running destructive migration tests against persistent data. The cloud container build previously required `GROUPIFY_CONTAINER_BUILD_CA="$CODEX_PROXY_CERT"` when that certificate variable was available.
- No physical Android device/ADB proof has been recorded. Android JavaScript export and rendered tests do not replace native device validation.
- Google Drive access and official legal/provider pages previously failed with proxy CONNECT 403. Retry access when available, then reconcile this repository snapshot with the editable Drive tracker. Do not assume Drive was synchronized.

Start the next chat by sharing this file and the branch name. Ask the new assistant to inspect the working tree before editing so it retains the in-progress Phase 5 work.
