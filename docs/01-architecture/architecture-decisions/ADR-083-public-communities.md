# ADR-083 — Public communities: Discover and join

**Status:** In review. B10 in the [design implementation plan](../../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need).
On 2026-12-19 the owner approved B10 ("Discover and join public communities … OD-14 go for it"). This partly resolves
OD-14 ([open decisions](../../00-product/open-decisions.md#resolved-decisions)) for one way of joining: open joining of a
community its Leader has made public. It adds one column and uses no outside service.

**Decision.** A community is **private**, as every community has been, or **public**. A public community is listed on
Discover (design 05), and any rider with an active account can join it. Joining makes them a **Member**. A private
community is never listed and cannot be joined this way. Every community starts private, and so does every existing
one, so nothing becomes discoverable until its Leader chooses that.

**Who decides.** Only the community's **Leader** makes it public or private again. The approved rule is that "Leaders
manage roles and membership", and opening a community to anyone is a membership decision (`manage_membership`).
Co-leaders manage rides, invitations, the description and announcements, but they do not open the community. The owner
can widen this later. Making a community private again stops it being listed and stops new joins. Everyone who is
already a member stays.

**What a joiner gets.** A rider who joins is a current member like any other, under the rules already approved: they see
the community's rides, announcements and member names and pictures ([ADR-073](ADR-073-member-names.md)). They can
explicitly join a live ride, and on it they see the live locations of riders who opted in. Their own name and picture
become visible to the community's members. The app says all of this before the Leader makes the community public and
before a rider joins.

**What Discover shows.** Only the community's name, its description ([ADR-075](ADR-075-community-description.md)) and
its count of members with active accounts. Discover lists no member names, rides or announcements. It leaves out
communities the rider already belongs to and archived communities.

**Server.**

- `GET /v1/discover/communities?q=&after=` lists public communities the caller is not in, newest ID first, 50 to a
  page. `q` matches anywhere in the name, ignoring case, and `%`, `_` and `\` match only themselves. It is NFC, trimmed,
  at most 100 code points and one line. An empty `q` means no search. Each item is `{id, name, description, memberCount}`.
- `POST /v1/communities/{communityId}/join` takes no input and returns 200 with the caller's membership, in the shape
  `/v1/me/communities` lists it. A rider who is already a member keeps their role, and nothing changes, so a retry is
  safe. A private, archived or unknown community gives the same 404, so joining cannot be used to find private
  communities. The community row is share-locked until the membership is written, so a Leader closing the community at
  the same moment either comes first (404) or after (the rider stays a member).
- `PUT /v1/communities/{communityId}/visibility` takes `{visibility: "private" | "public"}`. Only the Leader may call it.
- `/v1/me/communities` now includes `visibility`, so Community Details says "Public community" or "Private community".
- The column is `communities.visibility`, `NOT NULL DEFAULT 'private'` with a check that allows only the two values,
  plus a partial index on the public, unarchived communities. Rolling the migration back is refused while any community
  is public.
- Account erasure needs no change: it already removes the rider's memberships.

**App.** Groups' Discover tab, which said "Coming soon", lists public communities with their member count and
description, searches their names on the server and loads more 50 at a time. Join asks first, then opens the community
and adds it to My Communities. If the Leader made the community private in the meantime, the row drops out with a plain
message. On Community Details the header says whether the community is public or private. A community opened from a
ride or an activity item, where the visibility is not known, shows only its member count. The Leader's menu has "Make
public" or "Make private", each with a confirmation that says what changes. Help explains both.

**Not included.**

- Leaving a community, and a Leader removing a member. These are separate OD-14 questions, and Help says leaving is not
  available yet.
- Invitations and invite links to private communities, request-to-join with Leader approval, and the Share button on
  Community Details.
- Co-leaders changing visibility.
- Limits on how many communities a rider can join, abuse reporting and blocking. None is decided. A Leader who sees
  unwanted members can make the community private to stop new joins.
- Notifying Leaders when someone joins.

**Checks.** HTTP checks cover the documented shapes, `no-store`, refused queries and bodies, that a bad search, cursor,
id or visibility fails before any database work, and that no community lookup, leave or invitation route appeared.
Database checks cover communities starting private and unlisted, Leader-only visibility, joining as a Member, the
joiner's new read access, joining again, Discover leaving out the rider's own, archived and private communities, a
private community answering like an unknown one, members kept after closing, search with `%` and `_`, paging 101
communities without repeats, concurrent joins, a join racing a close, the database check, and the refused rollback. App
tests cover reading and parsing visibility, the header wording, Discover's list, search, paging, the join confirmation,
a community closed in the meantime, and the Leader-only switch with its refusal.
