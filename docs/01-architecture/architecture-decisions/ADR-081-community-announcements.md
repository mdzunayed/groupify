# ADR-081 — Community announcements

**Status:** In review. B7 in the [design implementation plan](../../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need).
On 2026-12-19 the owner approved B7 as the plan describes it: Leaders and Co-leaders post, members read ("B7 Community
announcements … OD-15 (go for it)"). This partly resolves OD-15 ([open decisions](../../00-product/open-decisions.md#resolved-decisions)).
It adds one table and uses no outside service.

**Decision.** A community has announcements that are separate from ride chat. A Leader or Co-leader posts one, with a
title and a body. Every current member reads them on Community Details (design 06): the newest one on Overview, and all
of them on the Announcements tab. Ride announcements ([ADR-040](ADR-040-leader-ride-announcements.md)) stay as they
are: they belong to an active ride's chat, and only the Leader posts them.

**Who sees what.** Reading needs an active account and current membership of the community. Posting needs current
Leader or Co-leader membership, checked in the same transaction as the write (`manage_announcements`). An archived
community, or one the rider has left, refuses both. The author's name and role are shown only while the author is a
current member with an active account, as on the member list ([ADR-073](ADR-073-member-names.md)). Otherwise both are
null and the app shows "Former member".

**Server.**

- `POST /v1/communities/{communityId}/announcements` takes `{requestKey, title, body}` and returns 201 with the
  announcement. The title follows the ride title rule: NFC, trimmed, 1–80 code points and one line. The body follows the
  community description rule ([ADR-075](ADR-075-community-description.md)) with a limit of 1000 code points: NFC,
  Windows line ends become line feeds, trimmed, and no control characters other than line feeds. Posting again with the
  same key and text returns the first announcement. The same key with different text is a 409 conflict.
- `GET /v1/communities/{communityId}/announcements` lists them newest first, 20 to a page, with the last id as the
  cursor. Each item is `{id, title, body, createdAt, author: {accountId, displayName, role}}`.
- A new `community_announcements` table holds them, with database checks on the text sizes and a unique
  `(community, author, request key)`. Rolling the migration back is refused while any announcement exists.
- When a rider's account is erased, their announcements are deleted. They are the rider's own words, and an
  announcement has no place in an ordered ledger that would need a placeholder.

**App.** Community Details gets an Announcements chip. Overview shows the newest announcement first, as in the design,
with "View All". Members with no announcements see "No announcements yet". Leaders and Co-leaders get "Post an
announcement" in the more menu, a Post button on the empty state and a "Post Announcement" button on the tab. The post
sheet keeps its request key while the text stays the same, so trying again after a lost reply cannot post twice. If the
role changed in the meantime, the server refuses and the sheet says only Leaders and Co-leaders can post.

**Not included.**

- Editing or deleting an announcement. Which roles could remove one, and whether an author could, is a separate
  permission question.
- Push notifications or an unread count. The receipt means the announcement is stored and listed, not that anyone has
  seen it.
- Announcements on Home's Community Activity and the unread dot on Groups (B8).
- Members posting, and announcements outside a community.

**Checks.** HTTP checks cover the documented shapes, `no-store`, the text rules, refused queries and bodies, and that a
bad post fails before any database work. Database checks cover Leader and Co-leader posts read by every member, Members
and outsiders refused, retries under concurrency, a reused key with other text, paging 41 tied announcements without
repeats, former authors not named, the database size checks, the refused rollback, and erasure. App tests cover reading,
the empty state, paging, posting, the kept and renewed request key, and a refused post.
