# Business rules and relationships

Each bullet below is explicitly labeled as an **Approved decision** or **Open question**. Approved rules derive from the [product requirements](product-requirements.md). The permission matrix also identifies permissions that are open. Assumptions are listed separately in [assumptions](assumptions.md).

## Community and ride relationship

- **Approved decision:** A community is permanent and can contain multiple rides.
- **Approved decision:** A ride may be immediate or scheduled and may have a route and breakpoints. A completed ride is represented in ride history.
- **Approved decision:** The role vocabulary is exactly **Leader**, **Co-leader**, and **Member**. A separate Owner role is not approved.
- **Approved decision:** A community creator becomes its Leader. Leaders manage roles and membership; Leaders and Co-leaders manage rides and invitations.
- **Approved decision — 2026-11-14:** The community's Leaders and Co-leaders manage ride start and end. The owner explicitly selected community authority for these operations.
- **Approved decision — 2026-11-23:** Current community members can view its rides and explicitly join or leave an active ride. Ride roles inherit current community Leader, Co-leader and Member roles. Participation requires an explicit join. Tracking requires a separate opt-in.
- **Approved decision — 2026-11-23:** Any active, signed-in rider may create a community and becomes its initial Leader.
- **Approved decision — 2026-12-19:** A community is private unless its Leader makes it public. Any active rider may find a public community and join it as a Member. Making it private again stops new joins and keeps current members.
- **Approved decision — 2026-12-19:** Any member except a Leader may leave a community; a Leader hands over leadership first, which is not built yet. A Leader removes a Co-leader or Member, and a Co-leader removes a Member. Leaders and Co-leaders make invite codes that let anyone join as a Member, public or private, for 7 days ([ADR-085](../01-architecture/architecture-decisions/ADR-085-leave-remove-invite.md)). A rider with an open SOS leaves or is removed only once it is resolved.
- **Open question:** Role-assignment details, succession, leaving and removal, and invitation methods for private communities remain open. Current ride roles inherit community roles under the 2026-11-23 participation decision.

## Active-ride location and data lifecycle

- **Approved decision:** Location sharing takes place only during an active ride. Members explicitly join the active ride and enable tracking before their location is shared.
- **Approved decision:** Active ride participants can view each other's opted-in live location. This grant does not establish access to historical location data.
- **Approved decision:** GPS updates adapt to movement, speed, battery, and network conditions. Enabled active-ride tracking continues in the background and with the screen off, subject to Android permissions and platform constraints. Location can be recorded locally while offline, last-known location can be displayed, and recorded data can be synchronized later.
- **Approved decision:** A locally recorded location is not proof that the server or another participant received it. Distinguish locally recorded, successfully uploaded, and remotely received states using evidence of each state.
- **Approved decision:** Detailed location history is retained for 30 days and removed after that period except where retention is legally required. Applicable obligations and enforcement remain undecided.
- **Approved decision:** On an account deletion request, the account is deactivated immediately. Recovery is available for 30 days; afterward personal data is permanently deleted subject to legal retention requirements.
- **Approved decision:** Location, SOS, authentication, and account-deletion data are sensitive. This specification does not prescribe an unapproved schema, API, or access policy.
- **Open question:** GPS thresholds, the event starting location retention, local-copy enforcement, delayed synchronization, recovery mechanics, retained-data categories, permission boundaries, and interactions with community and ride records remain undecided.

## PTT, chat, and emergency rules

- **Approved decision:** In native Groupify PTT, tap once to start speaking and tap again to stop. Speaking duration alone must not trigger an automatic timeout. A disconnected or terminated audio session can release a stale lock without interrupting healthy transmission.
- **Approved decision:** Only one PTT speaker is active at a time. All active ride members may speak. A Leader or Co-leader can interrupt a Member who is speaking; that is the approved priority behavior recorded on 2026-11-24.
- **Approved decision:** Background and locked-screen PTT is required, subject to Android validation.
- **Approved decision:** Active ride participants can use group text chat, which has delivery/read status, Leader announcements, and offline queuing and synchronization where required.
- **Approved decision:** Active ride participants can manually activate SOS; it alerts active ride members with live or last-known location when available. Its status remains visible until resolved; a Leader or Co-leader can resolve the emergency. Emergency history is retained.
- **Approved decision (2026-11-30):** An SOS alert still goes to active ride members when neither live nor last-known location is available, with location clearly marked unavailable. An offline activation remains pending and retries automatically when connectivity returns; pending or server-accepted state must not be shown as recipient delivery.
- **Approved decision:** SOS, essential communication, and basic navigation remain free under the hybrid-freemium direction.
- **Open question:** PTT behavior between Leaders and Co-leaders, queuing, media handoff and stale-session recovery; permissions for other announcements and any chat access outside active ride participants; and emergency-history retention duration remain undecided.

## Role and permission matrix

**Approved decision:** The columns are the complete role vocabulary. A role's community-versus-ride assignment is not yet settled. ✓ means the brief explicitly grants the capability under the stated condition. **?** means no decision is recorded; it does not grant or deny access. **—** means no priority designation for that role is specified, not a fourth permission state. Rows marked with ? are **Open questions** until decided.

| Capability | Leader | Co-leader | Member | Condition / status |
| --- | --- | --- | --- | --- |
| Speak using ride PTT | ✓ | ✓ | ✓ | Approved for all active ride members; one active speaker at a time. |
| Receive PTT speaking priority | ✓ | ✓ | — | Leader and Co-leader may interrupt a speaking Member; peer priority remains open. |
| Make a Leader announcement | ✓ | ? | ? | Leader capability approved for active-ride chat; other roles are unspecified. |
| Post a community announcement | ✓ | ✓ | ✗ | Approved 2026-12-19: Leaders and Co-leaders post, every current member reads; ✗ means the decision denies it. Editing and removal remain open. |
| Resolve an emergency | ✓ | ✓ | ? | Leader and Co-leader capability approved; Member capability is unspecified. |
| Share own location | ✓ | ✓ | ✓ | Approved only during an active ride after explicit join and tracking enablement; ride-entry eligibility is open. |
| Trigger an active-ride SOS | ✓ | ✓ | ✓ | Approved for active ride participants. |
| Send or receive group chat | ✓ | ✓ | ✓ | Approved for active ride participants. |
| Manage rides and invitations | ✓ | ✓ | ? | Leader and Co-leader capability approved; invitation methods and other roles remain open. |
| Start and end a community ride | ✓ | ✓ | ? | Community Leader/Co-leader authority explicitly confirmed2026-11-14; no participation or tracking consent is implied. |
| Manage community roles and membership | ✓ | ? | ? | Leader capability approved; detailed assignment and other roles remain open. |
| Make a community public or private | ✓ | ✗ | ✗ | Approved 2026-12-19 as part of managing membership: only the Leader opens a community to Discover; ✗ means the decision denies it. |
| Join a public community | ✓ | ✓ | ✓ | Approved 2026-12-19 for any active rider, who joins as a Member; private communities cannot be joined this way. |
| Make an invite code | ✓ | ✓ | ✗ | Approved 2026-12-19: the code joins anyone as a Member for 7 days, public or private. |
| Leave a community | ✗ | ✓ | ✓ | Approved 2026-12-19; a Leader must hand over first, which is not built, so ✗ for now. |
| Remove a member | ✓ | ✓ | ✗ | Approved 2026-12-19: a Leader removes Co-leaders and Members, a Co-leader removes Members. |
| View another rider's live location | ✓ | ✓ | ✓ | Approved for active ride participants when the other rider has opted in. |
| View location history | ? | ? | ? | Historical access rules have not been specified. |

This matrix is deliberately incomplete. No unmarked capability, implied hierarchy, or assumption should be treated as authorization.
