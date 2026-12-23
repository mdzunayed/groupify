# Design restyle progress

## Version 2 (`design/groupify-master-design-pages-v2.pdf`, 78 pages)

Applies only what v2 adds to the v1 work below: full-bleed posters on Home and Ride details, the new sheets and states
(pages 12, 14, 18, 22, 24, 25, 27, 28, 30, 38, 42, 48, 50, 53, 58), the dark theme (pages 60–72) and motion (page 76).
Branch: `design/v2-restyle` (from `redesign-v2`). One commit per step. Nothing is pushed.

Seeing the pages: the same headless-Chrome rendering as v1 (below), all 78 pages at 1100×915. Screens are compared with a
local screenshot harness (`mobile/shots/`, excluded from git in `.git/info/exclude`): it renders scenes with the real
fonts and artwork in light and dark, using the fake APIs of the widget tests. Run `flutter test shots/shots_test.dart`
(add `--dart-define=SCENE=<prefix>` for one scene); PNGs go to the scratchpad.

### Steps

- [x] 1. Tokens with both themes: `GColors` ThemeExtension (light and dark values, `context.colors`), `GText`
      (`context.type.muted/caption/greeting`), colourless `AppText`, fixed tokens only in `AppColors`, `buildTheme(Brightness)`
      with every component themed, `ThemeMode.system`, `LightOnly` for the live, PTT and SOS screens, theme_test for the
      12 page-74 pairs in light and dark
- [x] 2. Shared pieces: v2 art (7 posters, dark Home map, updated roads, splash and welcome), `Poster` + `PosterSheet`
      (fade at night 60% behind all poster text), `RideArt.posterFor`, `showConfirmSheet`, `showInfoSheet`, `InfoRow`,
      `EmergencyNote`, `SkeletonBlock` (`widgets/sheets.dart`), `Motion` and `Pulse` (`widgets/motion.dart`)
- [x] 3. Home and tab bar: Home is a full-bleed `Poster` (greeting, name and bell on the art) with the rest of the page
      on a `PosterSheet`. Poster states: next ride (its poster, plate or LIVE sign, "Upcoming Ride"/"Happening now", the
      line, the arrow), first day (alpine, "Every ride starts with a crew.", Groups), no rides ("No rides planned yet",
      Plan), session ended (night, amber "Signed out", "Your session ended.", Sign in again). Loading (page 12) is a muted
      block with grey bars and skeleton tiles, read as "Loading your rides…". Locked PTT/SOS open the page-14 sheet with
      the emergency line and "See upcoming rides". Dark Home map in dark. The tab bar already matched (themed in step 1)
- [x] 4. Groups: Discover (page 18) is the coast poster card "New roads are coming soon." with an outlined "Create a
      community" that opens the existing create sheet. The description sheet (page 22) is "About <name>" with the label
      "Description", "Every member can see this", a "72 of 300" count (red and read as too long past the limit), Save, and
      a separate soft-red "Remove description" shown only when there is one; it saves an empty description, which the
      server already treats as removal. Groups and Community details take the dark tokens from step 1 (pages 62–63)
- [x] 5. Rides: search (page 25) takes the title's place as a pill field with a back arrow, searches every tab's
      loaded rides at once, says "N rides match “q”" and notes "Search covers the rides already loaded on this phone."
      (new `NoteBox`). "Who is riding?" (27) lists the led communities as radio cards with "Choose <name>". "When do you
      roll out?" (28) replaces the chooser and the two system pickers: a week strip of sign-like days, the time in
      15-minute steps, "Set …", "Pick another date" (system picker) and "When the group is ready"; still today to a
      year ahead and never a past time (`widgets/plan_sheets.dart`). Replace stops (30) is a ConfirmSheet that names
      what is cleared. Ride details (31, 65) is a full-bleed `Poster` with the sheet over its foot; tabs, formation,
      route and action bar unchanged. Start Ride (32) uses SheetTitle and InfoRows. `Poster` keeps its buttons, signs
      and title as separate screen-reader nodes; `RoundIcon` is its own node. Past cards already matched page 24
- [x] 6. Live ride, SOS, PTT, chat: "We do not guess" (38) replaces "About these numbers", with icon rows and Got it,
      and opens from a tap on a blank figure as well. Leave (43), End (44), Resolve (54), Discard (42) and Stop sending
      are confirm sheets with their existing labels; Resolve and Stop sending keep the not-an-emergency line, Discard
      quotes the message. PTT off (48) is an InfoSheet with the slashed-mic disc and the code's own reason, with "Open ride
      chat" only while chat is open to the rider. SOS unavailable is a sheet. SOS not sent (50): deep red, a still dashed
      ring, "Not sent yet", "Trying again on its own." only while it is, the white "Do not wait for this…" card and Try
      now / Stop sending under it. "SOS on this ride" (53): white cards with the red disc, name, time and "with a
      location", an Active sign, outlined Show on map and soft-red Resolve, the not-an-emergency line. Chat already took
      the dark tokens in step 1 (69)
- [x] 7. Profile and Settings: Delete saved route (58) is a confirm sheet, "Delete <name>?" with "It leaves your
      saved routes. Rides that already use it keep their route.", soft-red Delete and "Keep it"; removing the profile
      picture is a confirm sheet too, so no dialog is left in the app. The road credit on a saved route's drawing sits
      under it, whole, rather than over the stops and cut off at the card's edge. Dark pass on Profile, Settings,
      account closure and Saved Routes (pages 70–72), which took the tokens in step 1
- [x] 8. Sign in: dark pass on register, log in, recover and the code sheet (page 61). Fields keep their iconMuted
      edge on the dark sheet, and the form shows the logo drawn for dark grounds in dark (the ink logo disappeared there).
      Splash and Welcome are night in both themes and took the new art in step 2
- [x] 9. Motion (page 76): the formation rolls in once on Ride details (420 ms each, 60 ms apart, easeOutCubic, the
      Leader first); the route draws itself in 900 ms (easeInOutCubic) on the planning map and the no-tiles canvas when it
      first shows, when the road lookup returns and when a stop moves; plates flip up (260 ms, easeOutBack) the first time
      a ride appears in a list, in the first five cards only; every bottom sheet rises in 300 ms and leaves in 200 ms; the
      live screen's "In Progress" dot breathes every 2.4 s while the ride is open; the rider's own active SOS pulses every
      1.6 s in place of the 1.8 s endless loop. Loops are one short beat on a timer (`Beat`), so `pumpAndSettle` returns;
      with reduced motion everything is in its final place on the first frame and nothing loops
- [x] Final: full `flutter analyze` (no issues) and `flutter test` (307 passed); no backend changes on the branch, and
      nothing changed in `lib/api`, `lib/auth`, `lib/live` or `config.dart` (polling, idempotency keys, consent, secure
      storage and feature flags are as they were)

Last finished step: **Final**.

### Notes for the next session

- Theme-dependent colours come from `context.colors` (`GColors`); `AppColors` holds only colours that are the same in
  both themes. Removing a light-only name from `AppColors` makes the compiler list every use.
- The live, PTT and SOS active screens are pushed inside `LightOnly`, so they and the sheets they open look the same in
  both themes. Ride chat is themed (page 69).
- The LIVE sign uses `AppColors.liveSign` (white on it passes in both themes); `successText` is live *text*.
- Buttons and the More menu over artwork are a dark glass disc with a white icon in both themes (pages 10, 31).
- Motion lives in `widgets/motion.dart`: `Beat` (one beat per period, then still), `Pulse`, `PlayOnce` (plays when it
  appears and when its trigger changes), `PlateFlip`, `drawnPart` and `Motion.sheetFor` for every bottom sheet. All of
  them read `Motion.of(context)`, which is false with reduced motion.

### Where v2 differs from the PDF, and why

- Home, page 13: the live map card has no rider avatar or pin; Home's map stays an illustration (section 6).
- Home, page 14: the PTT sheet says the push-to-talk channel opens on a live ride; it never says sound is sent. With the
  session ended, a tap on a locked tile keeps the existing "Sign in again…" snackbar, since "See upcoming rides" cannot
  work signed out.
- Home, page 12: the loading block shows the greeting rather than a bar for the name, since the name is already known.
- Rides, page 24: Past cards keep the date, duration and recorded distance line, and say "12 joined · <community>"
  under it, rather than the design's two-line count and community: the duration and distance are real data.
- Rides, page 25: an empty search lists nothing until something is typed.
- Rides, page 28: "When the group is ready" stays, as a quiet button under "Pick another date", with its line
  "The ride is created now and starts when you press Start Ride." A time that has passed disables Set and says so.
- Rides, page 30: the message names the saved route and what it clears ('"Sunday Hills Loop" has its own stops.
  Using it clears the 2 breakpoints and the destination you set.'); "on this map" is left out because the button
  is also on the Details tab, where there is no map.
- Rides, page 31: Ride details keeps v1's Overview, Participants and Route tabs on the sheet.
- Rides, page 32: the sheet keeps v1's wording ("live for your community"), not "for all 18 riders", since the app
  cannot say who will see it.
- Live, page 38: the PDF's "Covered is blank because Groupify does not measure your distance yet" is not true of this
  app, so the sheet says Covered is blank until the rider shares their location on this screen, and keeps the code's
  lines on road and straight-line distances and on ETA.
- Live, pages 43 and 44: the sheets keep v1's messages, which say what happens to SOS and unsent chat messages.
- SOS, page 54: the sheet keeps "Resolve this SOS?" / "Resolve your SOS?" with Resolve and Keep active (the labels tests
  find), not "Is Sana K. safe?" with "Resolve SOS" and "Keep it active", and adds the not-an-emergency line.
- SOS, page 53: no Resolved rows, since the app keeps no resolved history; "Check again" shows only when a check
  failed, as before, so nothing new calls the server.
- SOS, page 50: the status card stays under the buttons, with the retry interval and what was saved; Close stays.
  Refused and not-saved keep their own titles ("Not accepted", "Not sent") and never say it is trying on its own.
- PTT, page 48: the message is the code's real reason (no voice service chosen yet, or the ride is closed); "Ride chat
  reaches everyone who joined." and "Open ride chat" show only while chat is open.
- Chat, page 42: the message quotes the draft (up to 120 characters) and keeps "Keep" as the cancel label, not
  "Keep it".
- Profile, pages 57 and 72: Saved Routes keeps v1's drawing of each route's real stops (a v1 decision) rather than
  the design's road-art cards; the Geoapify and OpenStreetMap credit sits under the drawing.
- Settings: the remove-picture sheet keeps "Keep" as its cancel label; the delete-route sheet uses page 58's "Keep it".
- Sign in, pages 6–8 and 61: v2 draws each form under a road poster (alpine, dusk, night) with the back arrow and
  wordmark on the art and the form on a sheet. The task's list of v2 changes names posters for Home and Ride details
  only, so the forms keep v1's layout (the road at the bottom, giving way to the keyboard, short screens and large
  text) and took the dark pass. Left for the owner to decide. The fields stay username and password, as in v1.
- Motion, page 76: the only live dot is the live screen's "In Progress" chip, so that is what breathes; the LIVE sign
  and NOW LIVE plates have no dot and stay still, and a rider's "Live" chip (their position, not the ride) does not
  breathe. The SOS rings breathe out and back in the first half of each 1.6 s beat, then rest, so tests can settle.
  Plates flip in ride lists (Rides, a community's Next out, Rides and Past); Home's next-ride plate and the Create Ride
  preview are not lists. The route draws itself while planning; a saved route in a list and the live map draw at once.
- Groups, page 18: the search and + buttons keep their v1 behaviour (search filters My Communities; there is no
  community search for Discover to use).

### Tests changed in v2, and why

- `theme_test.dart`: tokens come from `GColors.light` / `GColors.dark`. The text pairs run in both themes, the 12 page-74
  pairs keep their stated light ratios and pass 4.5:1 with their dark values, both themes take every colour from the
  tokens, a selected tab is near-white with dark text in dark, and `LightOnly` keeps the night screens light.
- `theme_test.dart`: white text over night at `posterScrim` (60%) passes 4.5:1 over every colour of every poster.
- New `sheets_motion_test.dart`: the confirm sheet resolves true only for its soft-red `TextButton` confirm (56 px), a
  swipe away is no, dark tokens in dark; the info sheet resolves true only for its action; a pulse settles between beats
  (so `pumpAndSettle` returns) and never runs with reduced motion; sheets take 300 ms in and appear at once with reduced
  motion; a poster starts under the status bar and keeps its text clear of the overlapping sheet; posters match each
  ride's road scene.
- `home_test`: "locked PTT and SOS explain on tap" now checks the page-14 sheet (behaviour 4.6) in place of the
  snackbar: title, message and emergency line, nothing sent, Close dismisses, "See upcoming rides" selects Rides; still
  no fading and two lock icons. New: the loading state shows skeleton blocks and its label, then the error notice and
  the quick actions; the poster starts under the status bar with the greeting below it.
- `description_test`: the sheet's copy follows page 22 ("About Mountain Riders", "Description", "Every member can see
  this", "N of 300" in place of "N / 300"); it also checks nothing offers removal before there is a description and the
  count is read as too long past 300. New: "Remove description" is its own soft-red FilledButton and removes the
  description even with text typed. The existing remove-by-emptying check is unchanged.
- `groups_test`: new test for Discover (page 18): the copy, no community listed, and "Create a community" opens the
  create sheet.
- `saved_routes_test`: the replace check expects the page-30 sheet ("Replace the stops you set?" and its message);
  it now also taps "Keep my stops" first and checks nothing changed, then Replace as before.
- New `rides_restyle_test.dart`: search across tabs with the count, the note, Clear and Close; "Who is riding?"
  radio cards and the chosen result; the date sheet (week strip, ±15 minutes, the Set label, past days and times
  refused, next week, the system picker, "When the group is ready", small phone with 1.6× text in both themes);
  Ride details poster (under the status bar, Back not read as a header, title is); Start Ride sheet pieces and Not yet.
- `home_test`: the poster test also checks the bell is not read as a header and the name is its own node.
- `live_ride_test`: the SOS list title is now "SOS on this ride" (page 53), and the test also checks the
  not-an-emergency line there. Everything else in the SOS flow is unchanged.
- New `live_v2_test.dart`: the not-sent SOS screen (copy, the white card, Try now and Stop sending, deep red, no
  pulse, the Stop sending sheet with the emergency note, small phone at 1.6×); a tap on the blank ETA opens "We do
  not guess" with truthful lines; PTT off on a closed ride offers no chat and never mentions sound; Leave and Resolve
  are confirm sheets, Resolve with the not-an-emergency line; the sheets fit a small phone at 1.6×.
- `layout_test`: new case for Rides search, Ride details (live and planned) and the whole Create Ride form with
  "Who is riding?" at 320×568 with 1.6× text in light and dark. It found two overflows in Create Ride ("Use a saved
  route" beside the Route label, and the dashed Add Breakpoint label); both labels now wrap.
- `layout_test`: new case for Discover and the description sheet at 320×568 with 1.6× text in light and dark.
- `layout_test`: new case for the live, ended and member posters and the locked SOS sheet at 320×568 with 1.6× text,
  in light and dark. `small()` now pumps a fresh tree first, so one call's state can't carry into the next.
- `saved_routes_test`: the delete check expects the page-58 sheet (title, message, soft-red `TextButton` Delete),
  taps "Keep it" first and checks the route stays, then deletes as before.
- `layout_test`: new case for Profile, Settings, Saved Routes and the delete sheet at 320×568 with 1.6× text in dark;
  it also checks the road credit is shown whole, under the drawing.
- `sign_in_restyle_test`: new test that in dark every form shows the dark-ground logo (still read as "Groupify"), the
  light theme keeps the ink logo, and a field's resting edge is iconMuted at 3:1 or more over the dark sheet.
  `openSignIn` takes an optional brightness; existing calls are unchanged.
- `layout_test`: new case for register, log in, recover and the code sheet at 320×568 with 1.6× text in dark.
- `road_test`: the planning map's first check now expects the line to draw itself (page 76): nothing on the first
  frame, then halfway through the draw, before the road is asked for, the straight dotted line from the first stop, cut
  short. Every later check (the road, the distances, the new stop's straight line) is unchanged.
- New `motion_test.dart`: the crew rolls in once, Leader first, on time, and is in place at once with reduced motion;
  Ride details, live Home, the live screen and the rider's own active SOS settle with motion on; `drawnPart` and
  `PlayOnce` (replays only when its trigger changes); plates flip in the first five cards only, the first time a ride
  appears, without delaying a tap; the live dot breathes only while live; the SOS pulses every 1.6 s and its rings stay
  still with reduced motion.
- `theme_test`: new test with animations disabled: the formation, plates, live dot, pulses and a sheet are in their
  final place on the first frame and nothing loops.
- `home_test`, `live_restyle_test`, `profile_restyle_test`, `ride_details_test`, `shared_pieces_test`: token references
  moved from `AppColors.x` to `GColors.light.x` (the tests run in the light theme). No check changed.

---

## Version 1 (`design/groupify-master-design-pages.pdf`, 50 pages)

Restyling the Flutter app (`mobile/`) to `design/groupify-master-design-pages.pdf`, page by page, as one system.
Branch: `design/pdf-restyle` (from `feature/TEST-TO-TEST`). One commit per step. Nothing is pushed.

Source order: (1) the safety, privacy and accessibility rules in the task, (2) what the code and backend do today, (3) the
PDF for layout, colour, type, spacing and copy.

## How to see the PDF pages

The Read tool cannot render this PDF on this machine (no poppler). The pages were rendered with the installed Chrome over the
DevTools protocol: a small Node script opens a blank tab per page, navigates it once to `file:///…pdf#page=N&view=Fit`,
waits 5 s and captures a 1100×915 screenshot. Re-create it in a scratch folder if needed; it writes nothing to the repo.

## Steps

- [x] 1. Tokens and theme (`theme.dart`, Barlow Condensed, hardcoded colours moved onto tokens, explicit live state in
      Ride details, theme_test with the 12 page-47 pairs)
- [x] 2. Shared pieces (flutter_svg, ride art, club patch, plate and sign, formation strip, route line, InlineState kinds,
      buttons, locked quick action). Sign-out order (4.1) and `AuthController.endSession()` for 401s (4.2) are in here too,
      because the shared session-ended state needs them.
- [x] 3. Home and tab bar (poster, locked quick actions that explain, static map card, Leaders-plan sheet, session-ended card)
- [x] 4. Groups (patch cards, role chip only where the rider leads, Start a community sheet with the amber retry notice,
      Community details with the overlapping patch, Joined label, Next out road-sign rows, crowned member avatars)
- [x] 5. Rides (Rides tab, Create Ride, route planner, Ride details, action bar, Start Ride sheet)
- [x] 6. Live ride, SOS, PTT, chat (night top bar with the ride's name, sharing card with the cleared notice, labelled
      markers, PTT off, SOS in the top bar, SOS confirm, active screen and banner, soft-red Resolve, PTT channel, chat)
- [x] 7. Profile and Settings (art hero with the avatar over it, Barlow stats, "Your patches"; labelled Settings fields
  with the conflict kept on the page; Saved Routes cards; Delete account headline with code boxes and "Keep my account")
- [x] 8. Sign in (night splash with the failed-check card, Welcome over the sunset road, "Join the ride." / "Good to have
  you back." / "Pick up where you left off." with labels above the fields and the road strip, code sheet with six boxes)
- [x] Final: full `flutter analyze` (no issues) + `flutter test` (251 passed), no backend changes on the branch, report

Last finished step: **Final**.

## Where the app differs from the PDF, and why

- **Sign-in fields** (pp. 6–9): the PDF shows a country code and phone number and says a code is texted. The app signs in
  with username + password (+ name on register) and a development code, so those fields stay; layout, headlines and buttons
  follow the PDF, and the subtitles do not claim an SMS.
- **Home map during a live ride** (p. 12): the PDF puts the rider's avatar on the map. Home's map stays a static illustration
  with no pins or avatars (safety rule), so the avatar and the old decorative dot are left out.
- **Ride details** (pp. 23–26): the PDF has no Overview / Participants / Route tabs. The app keeps them (every control
  stays) and puts the formation strip and the route line in Overview.
- **Live "Covered"** (p. 28): the PDF shows it always blank. The app shows it only when this screen measured the rider's own
  shared points, and "—" ("not available" to screen readers) otherwise. Kept as the code does it.
- **Not built** because the app has no such feature: the Rides search button (p. 20) and the dark theme (p. 13, reference only).
- **OTP boxes** (pp. 9, 45): drawn as six cells over a single text field, so autofill and existing tests keep working.
- **Leave, End and Resolve** (pp. 33, 34, 41): drawn as sheets in the PDF; they stay dialogs with their `TextButton`s, styled
  with the soft-red confirm and an outlined cancel.
- **Home activity rows** (p. 11): the PDF titles each row with the ride name and puts "Planned in Mountain Riders" under it.
  The app keeps its existing activity line ("Ride started: Riverside Cycle", which never invents a name for an untitled
  ride) as the title and the community name under it.
- **Home name line**: the waving-hand emoji is gone, as in the PDF.
- **Create Ride with no community at all**: the page-14 sheet is written for Members; a rider in no community gets the same
  sheet with "Rides are planned inside a community, and you are not in one yet."
- **Community details** (p. 18): the PDF shows "248 members" without "Private community", so the app drops it. The
  Overview keeps the existing "Ride Activity" list under "Next out", restyled; "Next out" shows live and planned rides first,
  then the latest finished ones, up to three, as the PDF does.
- **Club patches**: the artwork has four reference patches. Every community gets its own from a stable hash of its id:
  one of the four shapes, one of eight field/trim palettes (the first four are the reference ones) and one of six symbols,
  built as SVG in code, so patches are not limited to four.
- **Avatars without a picture** (p. 19): two initials from the rider's own name on one of seven dark discs picked by account
  id, all ≥ 4.5:1 with white. A rider with no name gets the person icon, not invented initials.
- **Ride details hero** (pp. 23, 25): the PDF adds the vehicle type to the hero line; the app shows "when · community" and
  keeps the type out of the hero, because untitled rides already use it as their name.
- **Ride Leader section**: the separate Leader card is gone; the formation caption says who leads ("Rohan M. leads this
  ride." / "You lead this ride." / "N riders joined. X is leading.") and the crown marks the Leader in the strip.
- **Route line** (pp. 21, 23): the PDF starts with a "Start" point. The backend stores only breakpoints and a destination,
  so the first stop is "Breakpoint 1" with the start marker, and no start place is invented.
- **Finished ride** (pp. 26, 27 differ): page 26 shows a note and no buttons, page 27 a disabled bar. The app uses page 26:
  the "This ride has finished" note at the top of Overview, and no action bar.
- **Rides cards** (p. 20): the rider count stays on the detail line ("18 joined · Mountain Riders") rather than beside the
  time, so the time line never wraps on small phones.
- **Start Ride sheet** (p. 24): "all 18 riders" becomes "live for your community", because the app does not know how many
  riders will see it; the facts list only what has loaded (going count, saved route, location note).
- **Route planner** (pp. 21–22): restyled (ink chips, numbered pins, Barlow figure), with its existing strings and controls
  kept, since tests and riders rely on them.
- **Section headings** with an action ("The route" / "Edit the route") put the action under the heading when both do not
  fit, as on a 320 px phone with large text.
- **Live map controls** (pp. 28–31): the riders button stays at the bottom left and the talk button sits just above the
  panel (the PDF puts riders in the right column and lets PTT overlap the panel's edge), so the map credits, scale bar
  and panel stay clear. On a short screen or with large text the talk button gets smaller and the follow button joins
  its row.
- **SOS in the top bar** (4.8, pp. 30–31): in this app the panel never covers the map; the map gets shorter instead. So
  SOS moves to the top bar whenever the map area has no room for the SOS and talk buttons under the top bar and sharing
  card (a short phone, large text, or the panel with an SOS banner). It calls the same SOS action, so every guard and the
  confirmation sheet stay. With large text it sits beside "Live · N riders" so the ride's name keeps its room.
- **Sharing card** (p. 28): keeps the app's lines (distance to the next stop, when the server last received a point)
  instead of "Your ride can see you", which the app cannot confirm. After Groupify left the screen, the card itself turns
  amber with "Sharing stopped" and the full notice (p. 29); a notice about rider positions only stays as its own amber card.
- **Live figures** (p. 28): "Covered", "Remaining" (or "To destination") and "ETA", as the code measures them, not
  "Route"; unknown figures stay "—" and read as "not available".
- **Participants** (p. 30): riders who share get initials, role and a Live or Last seen chip; riders who do not share stay
  in the existing list below ("Not sharing their location" / "On this ride").
- **Ride Info** (p. 31): the route line starts at "Breakpoint 1" (no start point is stored) with no start time per stop;
  one line keeps community, ride type, start time and the rider's role.
- **Map pins**: breakpoints keep their numbers (white with a route-blue ring) so riders can match them to the stop list.
- **SOS confirm** (p. 38): "Riders on <ride> see it when Groupify is open on their phone…" instead of "All riders … will
  see it", and the location line says what is really attached (or that it is unavailable) instead of "Your current
  location goes with it".
- **SOS active** (p. 39): the subtitle stays the server-recorded line; "Shown on 12 of 17 riders' apps" stays a check
  row with when it was checked. Sending, retry, stop and share-location actions are unchanged.
- **SOS banner** (p. 40): "<name> needs help" with Show on map and Resolve when one other rider's SOS is active (Resolve
  only for Leaders and Co-leaders, as before); several show a count and open the list.
- **Resolve** (p. 41): stays the dialog "Resolve this SOS?" with "Resolve" (the PDF says "Is Sana K. safe?" / "Resolve
  SOS"), now with the soft-red confirm (4.7) and an outlined "Keep active".
- **PTT** (pp. 35–37): the open channel reads "The channel is open" as in the PDF. While the rider holds the floor the
  button stays "Tap to stop" (the PDF says "Release") because the floor is tap to talk, tap to stop, not hold; the
  holder card with role and time is kept under the text.
- **Chat** (p. 32): announcements read "Announcement from <name> · time"; the composer hint is "Message your ride".
- **Profile** (p. 42): the rider line stays "Motorcycle rider · Joined Jan 2024" (the PDF says "Rider since Jan 2024"),
  which the existing tests check. Unknown stats stay "—" and read "not available", with the caption saying why.
- **Settings** (p. 43): "Add picture" stays until there is a picture. The picture help line, the counters and the vehicle
  field are kept. A save refused because the details changed on another device used to be a snackbar; it is now the
  page-43 amber notice with Reload, which reloads the details (the same request as Retry). Other save errors stay
  snackbars.
- **Saved Routes** (p. 44): each card keeps the drawing of its real stops, full width under the name, instead of a small
  road picture, because the road's OpenStreetMap credit must stay readable. The count line keeps "Only you see these".
- **Delete account** (p. 45): the password step and the four points about what happens are kept above the code; the code
  is six boxes over one field. "Deactivate account" gets the headline "Taking a break from riding?".
- **Splash** (pp. 3–4): the logo, "Groupify" and "Move Together." are drawn over `splash.svg` instead of the old photo and
  lockup image. While checking, the spinner reads "Checking your session". The failed-check card keeps "Try again".
- **Sign in** (pp. 5–9): each field keeps its name inside it while empty, as well as the label above, so screen readers and
  autofill name it (the label above is not read twice). The road strip under the form hides with the keyboard, on screens
  under 700 px, with large text and while a notice shows. The code sheet says "Code for <username>" (nothing is texted)
  and "In development the code is 222222."; Verify stays enabled and asks for all six digits instead of waiting for them,
  as before. Welcome dims its picture with large text or on short screens so the white words keep 4.5:1.
- **Artwork** was already unzipped at `design/groupify-artwork/groupify-artwork/` (no zip file). `desert.svg` is "Canyon".

## Tests changed and why

- `theme_test.dart`: the `canvas` token was removed (fields are white now, per page 49), so its two pairs went. Added the 12
  page-47 pairs (each ≥ 4.5 and within 0.1 of the stated ratio), more token pairs, a type-scale check and a check that the
  theme takes its colours from the tokens.
- `names_test.dart`: avatars without a picture now show up to two initials (page 19), so "Tania A." shows "TA", not "T".
  The check that only the Leader has a picture is unchanged.
- New `shared_pieces_test.dart`: sign out clears the token and session before the logout request and still signs out on a
  401, a network error or a 503; `endSession` forgets the session and the account's rows and leaves the session-ended note;
  a 401 load shows "Sign in again" (not Retry) and signs out; other failures keep Retry on amber; every SVG asset parses;
  ride art and patches are stable; plates say the state and date in words and fit at 320 px and 1.6× text; initials; the
  locked quick action is not faded and explains on tap; selected tabs are ink and keep their selected state.
- `theme_test.dart`: white on every avatar disc ≥ 4.5:1.
- `counts_test.dart`: the Home map card now reads "Your live map" with the ride name and "Open the live map" (page 12) in
  place of "Live · Riverside Cycle" / "Tap to see riders on the live map". The test checks the new copy and the card's
  screen-reader label "Open the live map of Riverside Cycle".
- New `home_test.dart`: a Member's Create Ride and Plan open the Leaders-plan sheet and do not switch tabs (4.3); its two
  buttons go to Groups and open "Start a community"; locked PTT and SOS explain on tap and send nothing, with no fading
  (4.6); a live ride turns the poster live, unlocks PTT and SOS and keeps the map free of pins and avatars; a 401 shows
  "Your session ended." with "Sign in again", locks all four actions and drops Retry (4.2); the tab bar's selected state.
- `counts_test.dart`: Community details now reads "248 members" with a "Joined" label (page 18), not "Private community ·
  248 members"; the test checks both.
- New `groups_test.dart`: the role chip shows only where the rider leads; a lost create keeps the name, shows the amber
  notice and Cancel, and Retry sends the same idempotency key and name; "Joined" is a label, not a button (4.10); the
  community patch is labelled; Members keep My Rides and do not see Plan Ride.
- `shared_pieces_test.dart`: UUIDs that differ in a few characters get different patches and roads (the hash now mixes its
  bits; before, two such communities got the same patch).
- `counts_test.dart`: Ride details no longer prints " · 18 participants" in the header; the count is in the formation
  caption ("18 riders joined.") and the Participants tab ("Participants (18)"). A planned ride with nobody going reads
  "Nobody is going yet." under "Starts when the group is ready · Mountain Riders".
- `going_test.dart`: the going count is read from the formation caption ("1 going." / "2 going.") instead of the old
  header line. No going test tapped Start Ride, so the new confirm step (4.4) is covered in `ride_details_test.dart`.
- `names_test.dart`: the Leader's name moves from the old Leader card into the caption ("3 riders joined. Rohan M. is
  leading."); the formation strip's label starts with the Leader and the crown is inside it; a finished ride says "3 riders
  joined." and never calls anyone leading; the rider's own planned ride says "You lead this ride."
- `road_test.dart` and `stop_names_test.dart`: route stops now read "Lakeview Point, Destination · 18 km by road from stop 1"
  and "Breakpoint 2 · N km from stop 1" (page 23 route line) in place of the old one-line labels. The checks still require
  the stop names, the order and the by-road wording.
- New `ride_details_test.dart`: Start Ride asks first, "Not yet" sends nothing and confirming sends one start (4.4); a
  manager's "I'm going" is the quiet FilledButton style (4.4); "This ride has finished" is a label, not a button, and a
  finished ride has no action bar (4.10).
- New `layout_test.dart`: Home, Ride details (live, planned, finished) and the Start Ride sheet render at 320×568 with text
  at 1.6× without overflow. Live ride and SOS confirm get the same check in step 6.
- `live_ride_test.dart`: the live screen's title is now the ride's name (page 28), so "Active Ride" checks became a header
  check on the ride's name and "In Progress" for "still on the screen". After Groupify comes back, the sharing card reads
  "Sharing stopped" with Share beside the full cleared notice (page 29), in place of "Share your location". The SOS
  confirm is "Send SOS to your ride?" with the not-an-emergency box (page 38); the active screen is "SOS is active"
  (page 39); another rider's SOS reads "Rider ·abcd needs help" (page 40), and its map marker now says "SOS · Rider ·abcd",
  so "SOS" alone is only the button. PTT reads "Group channel" and "Voice not connected" (page 35); announcements read
  "Announcement from …" (page 32). Every other check is unchanged.
- `ptt_test.dart`: the same PTT header and voice pill; the free floor reads "The channel is open" (page 35).
- New `live_restyle_test.dart`: PTT off on a closed ride shows "PTT off" and a tap explains (4.5); SOS moves to the top bar
  on a 320×568 phone at 1.6× text, sends nothing before confirming and keeps the not-an-emergency line (4.8), and stays over
  the map when there is room; the Resolve, End and Leave confirms use dangerBackground (4.7); the banner's Resolve opens the
  same dialog; markers and rows say Live or Last seen with initials; SOS markers are named and no rider marker shows while
  positions are off; chat discard asks first and Keep keeps the message (4.9); announcements are ink cards with the crown.
- `layout_test.dart`: the live ride (every tab), the SOS confirm and the SOS screen render at 320×568 with 1.6× text.
- `theme_test.dart`: pairs for the new SOS card colour and the step-6 text on SOS red, white and night.
- `account_test.dart`: Delete account now has the page-45 headline, so in the test font the page runs past the window and
  the test scrolls to "Request deletion" before tapping it. The rest of the flow and its checks are unchanged.
- New `profile_restyle_test.dart`: Profile's settings button is on the art; the avatar shows initials; unknown distance
  reads "Distance: not available"; one labelled patch per group and none without groups; Settings labels are read with
  their fields; a conflict stays on the page until Reload, which loads the details again; Saved Routes names are Barlow and
  delete is 44 px with a soft-red confirm; "Keep my account" leaves and sends nothing; the code boxes sit over one field
  with one-time-code autofill and show each digit.
- `layout_test.dart`: Profile, Settings, Saved Routes and Delete account render at 320×568 with 1.6× text.
- `account_test.dart`: the log in and recover titles are now "Good to have you back." and "Pick up where you left off."
  (pages 7 and 8) in place of "Log in to Groupify" and "Recover your account". The flow and every other check are unchanged.
- New `sign_in_restyle_test.dart`: the failed session check says the rider is still signed in and Try again retries; the
  checking splash is labelled; Welcome's promise is a header and its two buttons open "Join the ride." and the log in
  form; each field's name is read once; the road strip shows on a tall phone and hides on a short one; the code sheet has
  six boxes over one field, a 44 px Close that sends nothing, and still asks for all six digits before verifying.
- `layout_test.dart`: Welcome, log in, the code sheet and the failed session check render at 320×568 with 1.6× text
  (this found Welcome and the splash overflowing, now scrollable).
- `theme_test.dart`: white on the dimmed Welcome picture passes 4.5:1 over each of its sky colours.
