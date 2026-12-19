# Design implementation plan — page by page

Source designs: [`design/Groupify app screens-page by page/`](../../design/Groupify%20app%20screens-page%20by%20page/) (01–13 screens, 14 design system).
Written 2026-12-15 against `main` at `c7f6c6b` plus the uncommitted redesign work in the working tree.

> **Later on 2026-12-15:** the owner chose Flutter on the existing backend. The screens are built in the Flutter app in
> [`mobile/`](../../mobile/README.md), and the Expo app was removed
> ([ADR-066](../01-architecture/architecture-decisions/ADR-066-remove-expo-app.md)). The owner decisions (D1–D10), screen
> steps and backend items below still apply; the Expo implementation notes (Expo SDK docs, `src/app` routes,
> `src/theme/tokens.ts`, `npm run check`, `app.json`) are history. Their Flutter counterparts are `mobile/lib/screens`,
> `mobile/lib/theme.dart`, `flutter analyze` with `flutter test`, and the native projects in `mobile/android` and
> `mobile/ios`.

This plan brings every screen to the design without breaking the rules already in
[open decisions](../00-product/open-decisions.md), [business rules](../00-product/business-rules.md)
and the [implementation status](implementation-status.md). Where a design shows
something the backend cannot yet supply, the screen keeps the design's layout and
shows a true empty or unavailable state. It never shows sample data as live.

---

## 0. Ground rules for every page

1. **Before coding.** Expo SDK is **58**. Check `https://docs.expo.dev/versions/v58.0.0/` for every Expo/Router API you use (see `AGENTS.md`). Install packages with `npx expo install`.
2. **Matching the design.** Use tokens from `src/theme/tokens.ts` only: no raw hex values or font names in screens. Spacing is 4/8/12/16/24/32. Radius is 8/12/16/20. Icons are 20/24/28. Screen padding is 24 (the design's 60 px at 2.5×).
3. **Truthful data.** Every number, name and status comes from an API response. If the field does not exist yet, the slot shows an empty/unavailable state and the gap goes into the backend list (§3).
4. **Accessibility.** Touch targets are at least 48 pt. Every icon-only button has a label. Headers use `accessibilityRole="header"`. Text contrast is AA (the design's Muted `#8A8F98` is for icons only, as `tokens.ts` already notes). Respect reduced motion.
5. **Definition of done for a page:**
   - It matches the design PNG side by side at 390×844, and does not break at 320×568 or with 2× text.
   - Loading, empty, error and offline states exist.
   - A Router/UI spec exists in `tests/navigation/`.
   - `npm run check` passes (lint, typecheck, unit tests, navigation tests).
   - A short entry is added to [implementation status](implementation-status.md).
   - It is committed on its own branch: `task/ui-NN-<page>`.

---

## 1. Decisions needed before the affected pages

These designs conflict with recorded owner decisions. A design PNG does not by itself
approve a change (OD-19).

**Status 2026-12-15: the owner approved every recommendation below** (recorded in
[open decisions](../00-product/open-decisions.md#resolved-decisions)). On 2026-12-19 the
owner approved the copy for D10's two extra slides, and they are built.

| # | Conflict | Recommendation | Blocks |
|---|---|---|---|
| D1 | **Typography.** The design uses Montserrat; the owner approved Inter. The working tree has already switched to Montserrat. | Approve Montserrat and record it as resolved under OD-19. Otherwise revert `fonts` in `tokens.ts`. | All pages (Phase A) |
| D2 | **Phone login (03).** The design has a country code, a phone number and Send OTP. The approved development login is username + password + test OTP `222222`. Production SMS is OD-04. | Keep username/password for now and restyle it to the design's layout. Add phone + OTP only when an SMS provider is approved (OD-04/OD-20). **2026-12-19:** the owner approved phone sign-in now, beside username login, through a provider-neutral sender (B13, [ADR-084](../01-architecture/architecture-decisions/ADR-084-phone-sign-in.md)); the provider is still open. | 03 |
| D3 | **PTT interaction (11).** The design says "Release to stop" (hold to talk). The approved behavior is tap to start, tap to stop (T081). | Keep tap-to-talk and change the label to "Tap to stop". | 10, 11 |
| D4 | **"Nearby Riders" map on Home (04).** This would share location outside an active ride, which breaks the active-ride location boundary. | Show the map card only while the rider is in an active ride ("Your ride, live"). Otherwise show a static, non-location illustration with a "Start or join a ride" call to action. | 04 |
| D5 | **Dark mode (14).** The design system shows light and dark themes. No dark mode is approved. | Defer it. Build tokens as a theme object now so dark mode can be added later without touching screens. | 13 Settings |
| D6 | **"Admin" label (06)** versus the Leader/Co-leader/Member vocabulary. | Show the real role: "Leader" or "Co-leader". | 06 |
| D7 | **"Cancel SOS" (12)** versus resolution by a Leader/Co-leader. What cancel means is open (OD-18). | The triggering rider may mark it "I'm safe". This needs a backend rule and an ADR. Until then, the button reads "Close" and the SOS stays active until a Leader/Co-leader resolves it. | 12 |
| D8 | **Out-of-roadmap features**: Discover public communities, Share, community-level announcements, Saved Routes, calling the ride leader, Help & Support. | Build Discover, announcements and Saved Routes in later phases (§3). For "Call", use only in-app chat until phone sharing gets a privacy decision. | 05, 06, 09, 13 |
| D9 | **Turn-by-turn navigation and ETA (10)** need a routing provider (OD-05). | Phase 1: show straight-line distance to the next breakpoint and the destination, labelled "direct distance". Phase 2: add turn-by-turn after OD-05. | 10 |
| D10 | **Onboarding pager dots (02)** imply 3 slides; only one exists. | Approve copy for 2 more slides (Safety, Communication). Otherwise remove the dots. **2026-12-19:** copy approved ("Stay together. Stay safe." and "Talk to your crew."); the three-slide pager with dots is built. | 02 |

---

## 2. Phase A — Foundation (do first, about 1 week)

### A1. Secure the in-progress redesign
The working tree has about 23 modified files and 10 new ones: Montserrat tokens, Splash,
OtpField, SegmentedControl, Icon, Artwork, ScreenHeader, IconButton and a `groups.tsx` screen.

- Run `npm run check` and fix any failures.
- Commit to `task/ui-foundation`. Keep the unrelated `.idea/` folders out of the commit and add them to `.gitignore`.
- Check that the `assets/images/design/*.jpg` files are licensed for use. They come from the supplied design sheet.

### A2. Complete the design-system components (screen 14)
| Component | Status | Work |
|---|---|---|
| `Button` primary / secondary / text | exists | Add a `danger` and a `dark` variant (Cancel SOS, Release). Check the 56 pt height and 16 radius. |
| `SegmentedControl` | exists | Add a `scrollable` chip variant (06: Overview · Members · Announcements). |
| `IconButton` | exists | Add `round` variants: outline (09 call/chat), translucent dark (10 back), elevated map control (10). |
| `Toggle`, `Checkbox` | missing | Build them; Settings needs them. |
| `Card`, `ListRow` (icon · title · meta · chevron · unread dot) | ad-hoc in screens | Pull them out of home/groups and use them in 04, 05, 07, 13. |
| `StatRow` (3 columns with dividers) | missing | Used by 10 and 13. |
| `Avatar` (photo, initials, role badge such as the crown) | missing | Used by 09, 11 and 13. Use the profile photo API. |
| `HeroHeader` (full-bleed art, back + more buttons over it) | missing | Used by 06 and 09. |
| `BottomSheet` (rounded top, drag handle) | missing | Used by the 03 OTP sheet and the 10 ride panel. Check the Expo 58 docs and `@expo/ui` before adding a library. |
| `PulseRings` (animated concentric rings) | missing | Used by 11 and 12. Use Reanimated and respect reduced motion. |
| `StatusPill` (Going, In Progress, Live) | missing | Used by 09 and 10. Always pair the colour with text. |
| `QuickAction` tile, including the danger tile | in home.tsx | Move it to components and add a danger variant for SOS. |

Add `tests/design-tokens.test.mjs` contrast cases for the new pairs: red on dark red (12) and the blues on ink (11).

### A3. Navigation restructure
Today, a flat Stack uses `router.replace` to act as tabs, and `rides.tsx` (562 lines)
holds the list, the community, create, details and the active ride all at once. The
designs need deep, linkable screens. Proposed tree, to be confirmed against the Expo
Router v58 docs:

```
src/app/
  _layout.tsx                    fonts + auth guard (exists)
  index.tsx                      02 Onboarding  (unauthenticated)
  sign-in.tsx                    03 Login / OTP (unauthenticated)
  (tabs)/_layout.tsx             Tabs + custom tab bar (BottomTabs)
  (tabs)/home.tsx                04
  (tabs)/groups/index.tsx        05
  (tabs)/groups/[communityId].tsx 06   (tab bar stays visible, as in the design)
  (tabs)/rides.tsx               07
  (tabs)/profile.tsx             13
  ride/new.tsx                   08   (?community=)
  ride/[communityId]/[rideId]/index.tsx  09
  ride/[communityId]/[rideId]/live.tsx   10
  ride/[communityId]/[rideId]/ptt.tsx    11  (presentation: fullScreenModal)
  ride/[communityId]/[rideId]/sos.tsx    12  (presentation: fullScreenModal)
  settings.tsx, profile/edit.tsx, help.tsx   13 sub-pages
```

Move the existing logic out of `rides.tsx` into hooks such as `useRide` and
`useCommunityRides` in `src/lib/`. The working components stay as they are:
`ActiveRideChat`, `ActiveRideSosControl`, `ForegroundRideSharing` and the others.
Update `tests/navigation/protected-routes.spec.tsx` for the new paths.

### A4. Shared data layer
Add a small cached query layer: an in-memory cache per `(communityId, rideId)` with
refetch when the screen gains focus. This lets Home, Rides and Profile share the
community and ride lists without fetching three times. Decide between a hand-rolled
hook and TanStack Query; the default is a hand-rolled hook to keep dependencies low.

---

## 3. Backend and contract additions the designs need

Each item is a separate branch with an OpenAPI update and integration cases, following the existing ADR practice.

| ID | Addition | Needed by | Depends on |
|---|---|---|---|
| B1 | **Community profile**: `description`, `visibility` (private/public), `memberCount`, plus `GET /communities/:id`. `memberCount` is done in the community list ([ADR-072](../01-architecture/architecture-decisions/ADR-072-rider-and-member-counts.md)), and so is `description` ([ADR-075](../01-architecture/architecture-decisions/ADR-075-community-description.md)); `visibility` is done with B10 ([ADR-083](../01-architecture/architecture-decisions/ADR-083-public-communities.md)) | 05, 06 | — |
| B2 | **Members list**: `GET /communities/:id/members`, paged, with display name, role and photo, plus ride participant lists. Done in review ([ADR-073](../01-architecture/architecture-decisions/ADR-073-member-names.md)); the owner chose to show names within the community | 06, 09, 10 | OD-14 for privacy |
| B3 | **Ride metadata**: `title`, `vehicleType` (motorcycle/bicycle), `participantCount`, `leader` summary. `title` and `vehicleType` are done ([ADR-061](../01-architecture/architecture-decisions/ADR-061-ride-title-and-type.md)), and so are the participant count ([ADR-072](../01-architecture/architecture-decisions/ADR-072-rider-and-member-counts.md)) and the leader summary, which is the rider who planned the ride ([ADR-074](../01-architecture/architecture-decisions/ADR-074-ride-leader-label.md)) | 04, 07, 08, 09, 10 | — |
| B4 | **Named breakpoints and destination**: a `label` on each point, the `routeName` and the straight-line `directDistanceKm` | 08, 09, 10 | — (geocoding needs OD-05) |
| B5 | **Cross-community "my rides" feed**: upcoming, joined and past rides across every community, so the Rides tab does not need a community picker first. Done in review ([ADR-080](../01-architecture/architecture-decisions/ADR-080-my-rides.md)) | 04, 07, 13 | — |
| B6 | **Profile summary**: aggregate rides, groups, distance and `memberSince`. Rides and groups come from the ride and community lists, `memberSince` (the account's creation month) is returned with the rider's own profile, and "km" adds up each rider's recorded ride distance ([ADR-077](../01-architecture/architecture-decisions/ADR-077-ride-distance.md)) | 13 | — |
| B7 | **Community announcements** (Leader/Co-leader post, members read). Ride-scoped announcements exist already. Done in review ([ADR-081](../01-architecture/architecture-decisions/ADR-081-community-announcements.md)); the owner approved it on 2026-12-19 | 06, 04 activity | OD-15 |
| B8 | **Community activity feed**: extend the ride events feed with community events (ride planned, announcement) across the rider's communities. Done in review ([ADR-082](../01-architecture/architecture-decisions/ADR-082-community-activity.md)), with the Home bell's Activity list | 04 | B7 |
| B9 | **PTT HTTP/WebSocket exposure** of the existing `ptt/speaker-slot.service`: who is speaking, request and release the slot, connected count | 10, 11 | OD-06 audio transport for real audio |
| B10 | **Discover and join** public communities. Done in review ([ADR-083](../01-architecture/architecture-decisions/ADR-083-public-communities.md)); the owner approved it on 2026-12-19. A Leader makes a community public, and any active rider joins it as a Member | 05 Discover | OD-14 |
| B11 | **SOS self-cancel ("I'm safe")**. Done in review ([ADR-079](../01-architecture/architecture-decisions/ADR-079-sos-self-resolve.md)) | 12 | D7 / OD-18 |
| B12 | **Saved routes**: a rider keeps a route's stops and road under a name and plans a later ride on it. Done in review ([ADR-078](../01-architecture/architecture-decisions/ADR-078-saved-routes.md)) | 08, 09, 13 | — |
| B13 | **"Going" on planned rides**: members say they are coming, so planned rides show "18 going" and list who. Done in review ([ADR-076](../01-architecture/architecture-decisions/ADR-076-ride-going.md)) | 04, 07, 09 | — |
| B13 | **Phone/SMS OTP**: sign in or sign up with a mobile number and a code, beside username and password. Done in review through a provider-neutral sender ([ADR-084](../01-architecture/architecture-decisions/ADR-084-phone-sign-in.md)); the owner approved it on 2026-12-19. No SMS provider is chosen, so development servers send nothing and accept 222222 | 03, 13 | D2 / OD-04 |

---

## 4. Phase B — Page by page

The order follows the user journey. Each page lists what the design shows, what exists now, the work, and what it is blocked on.

### 01 · Splash — *nearly done*
- **Design**: dark gradient, white "G" mark with the blue flash, "Groupify", italic "Move Together.", mountain silhouette, blue road ribbon.
- **Exists**: `components/Splash.tsx` with the lockup, tagline, mountains and status text.
- **Work**: check that the native splash (`app.json` expo-splash-screen) matches so there is no flash between the native and JS splash. Add the road ribbon if it is missing from `splash-mountains.jpg`. Show status text only after a 600 ms delay so a fast start stays clean.
- **Done when**: the cold start on Android shows no visible jump between the native and JS splash.

### 02 · Onboarding — *mostly done*
- **Design**: full-bleed illustration, "Ride. Explore. Belong.", body copy, pager dots, Get Started → button, "Already have an account? Log in".
- **Exists**: the welcome branch in `index.tsx`.
- **Work**: move it into its own route (A3). Settle the pager (D10): either build a horizontal pager with three slides and an animated pill indicator, or remove the dots. Get Started opens sign-up and Log in opens sign-in.
- **Blocked**: nothing. The three slides and their dots are built (D10, approved 2026-12-19).

### 03 · Login / OTP — *partly done*
- **Design**: back arrow, logo lockup, "Log in with your phone", country code and phone fields, Send OTP, then a bottom sheet with "Enter OTP", "Sent to …", 6 boxes, a resend countdown and Verify & Continue.
- **Exists**: username/password and register/recover modes, plus `OtpField`.
- **Work (under D2's recommendation)**: use the same layout with username/password fields. After submit, open the OTP **bottom sheet** (A2) over the form instead of replacing the page. Use 6 single-digit boxes with the focus ring as in the design, with paste and autofill support (`textContentType="oneTimeCode"`, `autoComplete="sms-otp"`). Add the resend countdown (UI only for the test OTP). Keep the recover and register links.
- **B13 (done in review, [ADR-084](../01-architecture/architecture-decisions/ADR-084-phone-sign-in.md))**: the form leads with a country picker and phone number; username and password stay one tap away.

### 04 · Home Dashboard — *partly done*
- **Design**: greeting with the first name, notification bell, 4 quick actions (Create Ride, Join Ride, PTT, SOS in red), a "Nearby Riders" map card, the Upcoming Ride card, Community Activity.
- **Exists**: greeting, 3 quick actions (Create, Join, Groups), a hero image, upcoming ride, communities list.
- **Work**:
  - Quick actions → Create Ride (`/ride/new`), Join Ride (Rides tab, Upcoming), **PTT** and **SOS**. PTT and SOS are enabled only when the rider is in an active ride and go to its PTT/SOS screen. Otherwise they are disabled, with a hint such as "Available during an active ride". SOS must never look available when it cannot send.
  - Map card follows D4: the live `LiveRideMap` mini-view only during an active ride, otherwise an illustration with a call to action.
  - The Upcoming Ride card uses the image, title, date, joined count and the blue arrow button (needs B3/B5; until then use the existing `rideTitle`/`rideWhen`).
  - Community Activity reads the B8 activity feed ([ADR-082](../01-architecture/architecture-decisions/ADR-082-community-activity.md)): rides planned, started and ended, and announcements. Show "No recent activity" when it is empty.
  - The bell opens the Activity list (B8), with a dot for activity newer than the rider last looked on this phone. Do not show an inert button.

### 05 · My Communities (Groups) — *partly done*
- **Design**: "Groups" title, search and + icons, My Communities / Discover segment, rows with art, name, member count, an unread dot and a chevron.
- **Exists**: `groups.tsx` with the list, search and create.
- **Work**: header icon buttons, using a + sheet for create instead of the inline panel. SegmentedControl: My Communities | Discover. Discover lists public communities to join (B10, [ADR-083](../01-architecture/architecture-decisions/ADR-083-public-communities.md)). Use the `ListRow` component. Show the member count (B1); until then show the role. The unread dot is driven by announcements or events newer than the last visit, stored locally. Rows open `/groups/[communityId]`.

### 06 · Community Details — *new*
- **Design**: hero art, back and more buttons, avatar tile, name, "Private Community · 248 members", description, Joined and Share buttons, chips Overview / Members (n) / Announcements, an announcement card, View All.
- **Exists**: nothing. Today community selection happens inside `rides.tsx`.
- **Work**: a new route using `HeroHeader`. Overview shows the description, upcoming rides in this community (moved from `rides.tsx`), the latest announcement and a "Plan a ride" button for a Leader or Co-leader. The Members tab uses B2. The Announcements tab uses B7. "Joined" is the membership state; leaving a community needs OD-14, so it shows the state only for now. Share uses the native share sheet with an invite link only once invitations exist (OD-14). Until then, hide it. The more menu holds role-gated actions.
- **Blocked**: nothing for the header: it shows "Public community" or "Private community" (B10), and the Leader switches it in the more menu. Members (B2) and announcements (B7) are in review. Leaving, removing members and "Invite riders" with Share are in review ([ADR-085](../01-architecture/architecture-decisions/ADR-085-leave-remove-invite.md)); Share sends an invite code until there is a web domain for links.

### 07 · Rides (Upcoming / My Rides / Past) — *rewrite*
- **Design**: "Rides" title, search, a three-way segment, cards with image, title, date and time, participant count and a chevron.
- **Exists**: a community-first flow in `rides.tsx`, plus history.
- **Work**: a list across all communities: Upcoming (scheduled or active rides in my communities), My Rides (joined), Past (completed history). It needs B5. Until B5 exists, combine the per-community `list`/`history` calls through the A4 cache. Search filters locally. Active rides pin to the top with a "Live" `StatusPill`. Cards open `/ride/[c]/[r]`.

### 08 · Create Ride — Route planning — *rewrite of the existing form*
- **Design**: back + "Create Ride", segment Ride Details | Route, Ride Title, Ride Type (Motorcycle/Bicycle cards), Date & Time, Set Route on Map →, dashed "+ Add Breakpoint", and a Create Ride button pinned to the bottom.
- **Exists**: immediate/scheduled creation, the destination and breakpoint picker on `RideMap` (Android MapLibre).
- **Work**:
  - Ride Details tab: title, type selection cards (B3), and a native date/time picker (check `@expo/ui` / the Expo 58 docs) with a "Start now" option that maps to `immediate`.
  - Community picker when opened from Home with more than one community.
  - Route tab: the full-screen `RideMap` with destination and breakpoints, named by the rider (B4). Show a breakpoint list that can be reordered and removed.
  - Submit creates the ride and then PUTs the route (the existing two-step flow, with a key for idempotence). On partial failure, open the ride with a "Route not saved, retry" notice.
  - Only a Leader or Co-leader of the chosen community sees this screen.

### 09 · Ride Details — *rewrite*
- **Design**: hero art, back and more buttons, title, date, a "● Going · 18 participants" status, segment Overview / Participants (18) / Route, Ride Leader (avatar, crown, call and chat buttons), Route "128 km · Scenic Loop", the Breakpoints list, and a Start Ride button.
- **Exists**: ride state, join/leave, start/end, route map, SOS history, the event feed.
- **Work**: Overview shows the leader (B3), route summary (B4) and breakpoints. The Participants tab uses B2/B3. The Route tab shows `RideMap` read-only. The bottom button depends on role and state:
  - Member, not joined → **Join Ride**
  - joined, draft → "Leave ride", plus a note that it waits for the leader to start
  - Leader/Co-leader, draft → **Start Ride**
  - active → **Open Live Ride**
  - completed → no button, with the ride summary and SOS history
  
  The call button is hidden (D8). The chat button opens ride chat.

### 10 · Active Ride Hero — *new layout over existing pieces*
- **Design**: dark full-screen map, back button with "Active Ride · Live · 18 riders", a navigation instruction card, rider markers along the route, recenter and zoom controls, a group button, a large PTT button, an SOS button, and a bottom sheet with the ride name, "To Lakeview Point", an In Progress pill, time left, the segment Navigation / Participants / Ride Info, and stats Covered / Remaining / ETA.
- **Exists**: `LiveRideMap`/`NativeLiveRideMap` (Android), `ActiveRideLocations`, `ForegroundRideSharing` (consent and sharing), `ActiveRideChat`, `ActiveRideSosControl`, `ActiveRideEmergencyStatus`, `map-style.android.ts`.
- **Work**:
  - Dark map style variant. Markers come from real opted-in live locations.
  - Map controls (recenter, zoom).
  - The location-consent prompt appears before sharing starts. It reuses `ForegroundRideSharing`.
  - Bottom sheet tabs: **Navigation** shows the remaining distance and the next stop along the saved road ([ADR-071](../01-architecture/architecture-decisions/ADR-071-live-road-distances.md)), or straight-line distances labelled as such without a road or off it (D9), with covered distance from the rider's own samples. On the planned road, the next turn and an estimated ETA come from Geoapify's directions ([ADR-086](../01-architecture/architecture-decisions/ADR-086-directions-and-eta.md)); off it there are none. **Participants** shows live or last-seen states (the T075 local/uploaded/remote location states). **Ride Info** shows details, chat, and End Ride for a Leader/Co-leader.
  - The instruction card shows Geoapify's next instruction along the planned road (ADR-086), and is hidden off the road or without directions. Never fake "Turn right onto Hill Road".
  - The PTT button opens 11. The SOS button opens the existing confirmation, then 12.
  - Active SOS alerts from other riders appear as a banner above the sheet (`ActiveRideEmergencyStatus`).
- **Device work**: keep the screen awake while it is open. Validate the foreground service.

### 11 · PTT — Communication — *UI now, audio later*
- **Design**: close button, "PTT — Group Channel", "Lakeside Loop Ride · 18 connected", a pulsing mic disc, "You're speaking…", a waveform, a "Rohan M. · Listening…" speaker card, and a "Release to stop" button.
- **Exists**: a backend speaker-slot service (internal) with Leader/Co-leader preemption. There is no app UI or audio.
- **Work**: a state machine with the states idle → requesting → speaking → preempted, plus listening (someone else) and disconnected. It follows D3: tap to talk and tap to stop. B9 exposes the slot. Show "Interrupted by Leader" when preempted. Until audio transport exists (OD-06), the page is behind a development flag and says plainly "Voice not connected — floor control only". The waveform animates only while audio is captured. Request microphone permission with an explanation.
- **Blocked**: B9 for floor control, OD-06 for audio, OD-08 for locked-screen use.

### 12 · SOS Activated — *new screen over the existing flow*
- **Design**: close button, red pulse rings with a warning icon, "SOS Activated", an explanation, a 3-item checklist and a Cancel SOS button.
- **Exists**: `ActiveRideSosControl` (confirm, encrypted queue, retry), the activation receipt, and the receipt summary of app acknowledgements.
- **Work**: full-screen modal after confirmation. The checklist reflects **real state**, never assumed success:
  - "Sending…" → "Sent to server" (receipt) or "Queued, will retry" (offline)
  - "Location shared" or "Location unavailable" (from the receipt)
  - "Seen by N of M riders" from the acknowledgement summary, refreshed while the screen is open
  - "Ride leader alerted" only once the leader's acknowledgement is recorded
  
  The bottom button follows D7. Closing returns to 10 with a persistent red banner.
- **Copy**: "has been shared" must not appear before the receipt (business rule: delivery unconfirmed).

### 13 · Profile — Settings — *rewrite*
- **Design**: "Profile" title with a gear icon, avatar, name, "Rider · Joined Jan 2024", stats (Rides / km / Groups), and menu rows: My Rides, Joined Groups, Saved Routes, Settings, Help & Support.
- **Exists**: a single long editor page with photo, name, vehicle, deactivate and delete.
- **Work**:
  - Profile becomes a summary page: avatar (photo API), name, role line, and stats from B6. "km" shows "—" with an explanation until distance exists.
  - Menu rows: My Rides (Rides tab, My Rides segment), Joined Groups (Groups tab), Saved Routes (the rider's own saved routes, [ADR-078](../01-architecture/architecture-decisions/ADR-078-saved-routes.md)), Settings and Help.
  - The existing editor moves to `profile/edit.tsx`.
  - `settings.tsx` holds account details, location sharing defaults, notifications, appearance (only once D5 is decided), Sign out, and the "Danger zone" with the existing deactivate and delete flows moved unchanged.
  - `help.tsx` is static help plus a contact link.

### 14 · Design system — *Phase A*
Covered by A2. Also update [`docs/04-design/design-system.md`](../04-design/design-system.md): it still describes Inter and the old reference images.

---

## 5. Suggested sequence and size

| Sprint | Scope | Backend in parallel |
|---|---|---|
| 1 | A1–A4 foundation; 01, 02 finish | B1, B3 |
| 2 | 03, 04, 05 | B5, B2 |
| 3 | 06, 07 | B4, B6 |
| 4 | 08, 09 | B7, B8 |
| 5 | 10 (live ride) and Android device pass | B9 |
| 6 | 12, 13 | B11 (if D7 is approved) |
| 7 | 11 (once OD-06 is chosen), polish, accessibility and device validation of all pages | B10, B12 as approved |

Sizes are rough (one developer): screens 1–5 are 1–2 days each; 06–09 are 2–3 days each; 10 is about 1 week including device work; 11 depends on the audio transport.

## 6. Risks
- **`rides.tsx` split (A3)** touches the most tested code: SOS, chat, location. Move the components unchanged first and restyle afterwards, so each step can be checked on its own.
- **Map on web/iOS.** `RideMap` and `LiveRideMap` only work on Android. Decide whether iOS and web are in scope. If not, those platforms show a "Map available on Android" panel.
- **Design-only fields** (km, ETA, turn-by-turn, "Nearby") can tempt fake values. Review every PR against rule 0.3.
