# ADR-080 — My rides across communities

**Status:** In review. B5 in the [design implementation plan](../../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need);
the owner asked for it on 2026-12-19 ("B5 … go for it"). It needs no database change and no outside service.

**Decision.** The Rides tab (design 07), Home (04) and Profile (13) show rides from all of a rider's communities. Until
now the app built that view itself: it read the first page of communities, then each community's rides, history and
statistics, one request per community each, for at most 10 communities. A rider in more communities saw "Showing rides
from your first 10 communities", Profile added up only those 10, and a slow network paid for every request. The server
now answers each view with one read across the rider's communities.

**Who sees what.** These reads show nothing a member cannot already see in each community: the rides of every community
the rider belongs to now, as that community's own list shows them, and only their own history and totals. An archived
community, or one the rider has left, adds nothing, as with the community reads. Each read needs an active account and
is one database statement, so it sees one moment.

**Server.**

- `GET /v1/me/rides` lists live and planned rides: live rides first, the latest started first, then planned rides, the
  soonest first. A ride that starts right away is planned for when it was created. Each entry is
  `{ride, community: {id, name, role}}`, with the ride as the community list gives it and the rider's role in its
  community. Pages hold 50. The cursor is the last ride's id, placed by that ride's current state, so a ride that started
  or ended between pages can come again or be passed over; the app shows a repeated ride once.
- `GET /v1/me/rides/history` lists completed rides the rider joined, the latest finished first, with the same fields as a
  community's history plus `community`.
- `GET /v1/me/rides/history/stats` gives the totals of that history: completed rides, duration, and recorded distance
  (ADR-077).

The existing community reads stay as they are; Community Details still uses them.

**App.**

- The Rides tab reads these lists instead of the per-community ones, so it no longer stops at 10 communities. When there
  are more than 50 rides, "Show more rides" (or "Show more past rides") loads the next page.
- Profile's Rides and km totals come from the statistics read, so they count every community.
- Home's next ride, PTT/SOS shortcuts and live map card read the same list. Community Activity lists planned and
  started rides from it, and the finished rides from the rider's own history. A finished ride the rider did not join no
  longer appears on Home; Community Details still shows it, and a community activity feed is B8.
- If one of these reads fails, the screen shows that rides could not be loaded, with Retry, rather than part of them.

**Not included.** Searching or filtering on the server (the Rides tab filters what it has loaded), a server list of only
the rides the rider is going to or has joined (My Rides filters the loaded list), and community events such as
announcements (B7, B8).

**Checks.** HTTP checks cover the documented shapes, `no-store`, passing the cursor on, refused queries and that a bad
cursor fails before any database work. Database checks cover the order across communities, the ride matching its
community list, archived communities, communities the rider never joined or left, history and totals across
communities, a deactivated account, and paging 61 tied rides without repeats. App tests cover reading the lists,
failing whole rather than partly, showing more without repeats, Home's activity, the Rides tab and Profile's totals.
