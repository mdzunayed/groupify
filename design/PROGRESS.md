# Design restyle progress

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
- [ ] 5. Rides (Rides tab, Create Ride, route planner, Ride details, action bar, Start Ride sheet)
- [ ] 6. Live ride, SOS, PTT, chat
- [ ] 7. Profile and Settings
- [ ] 8. Sign in
- [ ] Final: full `flutter analyze` + `flutter test`, report

Last finished step: **4**.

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
