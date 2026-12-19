# ADR-085 — Leaving a community, removing members, and invite codes

**Status:** In review. On 2026-12-19 the owner approved the recommended OD-14 rules ("go") for leaving, removal and
invitations ([open decisions](../../00-product/open-decisions.md#resolved-decisions)). It adds one table and uses no
outside service. The app adds one package, `share_plus`, for the phone's share sheet.

**Decision.**

- **Leaving.** Any member except a Leader may leave. The approved rule is that a Leader hands over leadership first, but
  handing over (and every other role change) is not built, so for now a Leader cannot leave at all. A rider whose SOS in
  the community is still open cannot leave until it is resolved, so an open emergency always has its rider in reach of
  the Leaders and Co-leaders who resolve it.
- **Removing.** A Leader removes a Co-leader or a Member. A Co-leader removes a Member. Members remove no one, and
  nobody removes a Leader or themselves (that is leaving). The same open-SOS rule applies. This widens the approved
  starter rule ("Leaders manage membership") to let Co-leaders remove Members, as the owner approved.
- **What leaving and removal do.** In one transaction the rider leaves any active ride of the community (`left_at`), is
  no longer going to its planned rides, and loses the membership. The existing membership triggers then revoke their
  location sharing and release the talk turn on its rides. Their ride history, chat messages and announcements stay,
  as they do when a rider leaves a ride. A removed rider is not banned: they can join again by Discover while the
  community is public, or with an invite code.
- **Invite codes.** A Leader or Co-leader makes an invite code. Anyone with an active account who has it joins as a
  Member, whether the community is public or private, for **7 days**. A code also stops working when the community is
  archived or when the rider who made it is no longer a Leader or Co-leader there (left, removed, demoted or erased).
  Nothing else revokes a code. There is no limit on how many codes are made or used.

**Why a code and not a link.** There is no web domain or app link yet (hosting is OD-03), so a link would have nowhere
to open. A code works today: Share sends it with a sentence saying where to enter it, and Groups has "Join with an
invite code". When a domain exists, the same code can sit at the end of a link.

**Server.**

- `POST /v1/communities/{communityId}/leave` — 204. Leader 409, open SOS 409, non-member 403.
- `DELETE /v1/communities/{communityId}/members/{accountId}` — 204. Yourself 400, role not allowed 403, not a member 404,
  open SOS 409.
- `POST /v1/communities/{communityId}/invitations` — 201 `{code, expiresAt}`. Leader or Co-leader (`manage_invitations`).
- `GET /v1/invitations/{code}` — the community's name, description, active member count, the code's expiry and whether
  the caller is already in it. `POST /v1/invitations/{code}/accept` joins as a Member and returns the membership as
  `/v1/me/communities` lists it; an existing member keeps their role. A malformed code is 400; an unknown, expired or no
  longer working code is the same 404.
- A code is 80 random bits written as 16 Crockford base32 characters in groups of four (`7KQ2-M9XD-4TRB-H3WP`). Riders
  may type it in any case, with spaces or dashes, and O, I or L for 0, 1 and 1. Only its SHA-256 digest is stored, in
  `community_invitations (code_digest, community_id, created_by, created_at, expires_at)`, with a check that a code
  lasts at most 7 days. Guessing a code online is not practical at 80 bits.
- Account erasure deletes the codes the rider made. Rolling the migration back is refused while any code still works.

**App.** Community Details' menu has "Invite riders" for Leaders and Co-leaders. It makes a code and shows it with its
expiry, Share (the phone's share sheet) and Copy code. The menu has "Leave community" for everyone but the Leader, with a
confirmation that says what leaving does. The Members tab shows a remove button beside each member this rider may
remove, with a confirmation. Groups has a key button, "Join with an invite code", which checks the code, shows the
community and its member count, and joins after a confirmation.

**Not included.** Handing over leadership and other role changes, so a Leader cannot leave yet. Request-to-join with
approval. Revoking one code early. Member limits (OD-09), bans and abuse reporting. Notifying a removed rider.
