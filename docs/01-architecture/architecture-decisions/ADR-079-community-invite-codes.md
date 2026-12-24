# ADR-079 — Community invite codes

**Status:** In review. On 2026-12-24 the owner chose how riders join a community: "Invite code", with the rider joining as a
Member at once rather than after a Leader approves. That answer also approved the new table. No outside service is
involved. This partly resolves OD-14 (invitations); role changes, removal, leaving and succession stay open.

**Decision.** Until now a rider could only create a community, so two riders could never end up in the same group. The
approved starter permissions already let Leaders and Co-leaders manage invitations (OD-15), so they make a short code and
share it however their riders talk (WhatsApp, Messenger, SMS, in person). A rider who enters a live code joins as a Member.
Codes read well aloud and survive retyping: eight characters from 32 letters and digits without 0, O, 1 or I, shown as
two groups of four (`7K4Q-M2XP`), with case, spaces and dashes ignored.

**Database.** A new `community_invites` table holds the code (primary key, checked against the alphabet), the community,
who made it, when, when it expires and when it was turned off. A partial unique index keeps at most one code per
community that is not turned off. A code works for seven days. An erased account's codes are deleted (riders who joined
with them stay). Rolling the migration back is refused while any code is stored.

**Server.**

- `GET /v1/communities/{communityId}/invite` gives the live code or `{"invite": null}`; `POST` makes a new one and turns
  off the previous one (201); `DELETE` turns it off (204). All three need the `manage_invitations` grant: Leaders and
  Co-leaders of a community that is not archived. Making codes for one community takes turns (an advisory lock), so two
  at once still leave one live code.
- `POST /v1/invites/join` with `{code}` adds the caller as a Member and answers `{id, name, role, alreadyMember}`. A rider
  who is already in the community gets it back with their role unchanged. An unknown, expired or turned-off code, or one
  whose community is archived, gives the same 404, so the answer says nothing about which codes exist.
- **Guessing.** With about 10^12 codes, a seven-day life and one live code per community, guessing is impractical, and an
  account that enters 10 wrong codes in 15 minutes gets 429 until the window passes. The count is kept in the server's
  memory, which suits the single backend process of today; several processes would each keep their own count, and a
  shared count (Redis) is the step when the backend scales out.

**App.**

- Community Details has "Invite riders" beside "Plan Ride" and in the menu, for Leaders and Co-leaders. The sheet shows the
  code, when it stops working, Share (the phone's share sheet, through the free `share_plus` package), Copy code, New code
  and Turn off; the last two ask first and say that riders who joined stay. A Leader alone on the Members tab is shown the
  same way in.
- Groups has "Join with a code" in the header, on the empty list ("Have a code? Join a community") and on Discover, which
  otherwise still says it is coming soon. The field formats as the rider types, joins once eight characters are in, and
  says plainly when a code does not work or when to wait. A joined community opens straight away.

**Not included.** Join requests a Leader approves, invite links that open the app, codes limited to a number of uses,
seeing who joined with which code, and removing members or leaving a community.

**Checks.** HTTP checks cover the documented shapes, refused queries, bodies and extra fields, non-JSON joins, the code
rules and the attempt limit. Database checks cover making, replacing and turning off codes, Co-leader and Member access,
joining once and again, expired, unknown and archived codes, racing joins and racing new codes, the limit, the table
checks, erasure and the refused rollback. App tests cover the code format, the Leader's sheet (make, share, new code, turn
off), who sees Invite riders, and joining from Groups with wrong, limited and good codes.
