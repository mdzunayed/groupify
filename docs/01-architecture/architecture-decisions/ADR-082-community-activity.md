# ADR-082 — Community activity and the Home bell

**Status:** In review. B8 in the [design implementation plan](../../05-development/design-implementation-plan.md#3-backend-and-contract-additions-the-designs-need);
the owner asked for it on 2026-12-19 ("B8 Community activity feed and the Home bell … go for it"). It needs no database
change and no outside service.

**Decision.** Home (design 04) has a Community Activity list and a notification bell. Until now Community Activity was
built in the app from the rider's ride lists. It showed only planned and live rides and the finished rides the rider
had joined, never announcements. The bell only switched to the Rides tab. Now one server read lists what happened
across the rider's communities, newest first: a ride planned, started or ended, or an announcement posted
([ADR-081](ADR-081-community-announcements.md)). Home shows the latest of it. The bell opens the whole list and shows a
dot when something new has arrived.

**Who sees what.** The read shows nothing a member cannot already see in each community. Ride events come from the
community's ride events feed (`ride_lifecycle_events`), ride titles from its ride list, and announcement titles from its
announcements. It covers every community the rider belongs to now. An archived community, or one the rider has left,
adds nothing, including past items. SOS, chat, locations and who joined a ride are not included. The read needs an
active account and is one database statement, so it sees one moment.

**Server.**

- `GET /v1/me/activity` lists items newest first, 20 to a page. Each item is
  `{id, kind, occurredAt, community: {id, name, role}, ride: {id, title} | null, announcement: {id, title} | null, mine}`.
  `kind` is `ride_created`, `ride_started`, `ride_ended` or `announcement`. A ride item has a ride and no announcement;
  an announcement item is the reverse.
- `id` is stable (`ride-started-<ride id>`, `announcement-<announcement id>`) and is the page cursor. Items with the same
  time are ordered by id, so paging neither repeats nor skips one. An unknown cursor, or one from a community the rider
  has left, returns an empty page.
- `mine` is true when the caller planned, started or ended the ride, or posted the announcement. The app uses it to keep
  the bell quiet about the rider's own actions.
- The existing per-community `ride-events` feed stays as it is.

**App.**

- Community Activity shows the three latest lines, as in the design ("Mountain Riders · New ride planned: Hilltop
  Sunrise · 12m ago"). Each ride appears once, at its latest step, so one busy ride does not crowd out the rest; each
  announcement has its own line ("Announcement: Rain plan"). An untitled ride is described without inventing a name. If
  the read fails, Community Activity says so with Retry and the rest of Home stays. With nothing to show it says "No
  recent activity".
- A ride line opens Ride Details. An announcement line opens Community Details on its Announcements tab.
- The bell opens an Activity list with every item and "Show more activity". Opening the list records on this phone the
  time of the newest item seen. The bell shows a dot when the latest activity holds something newer that the rider did not do
  themselves. The time is kept with the account's other rows in encrypted storage, so it goes on deactivation, a
  deletion request or a revoked session. It is never sent to the server, so it is not a read receipt. Neither the lines
  nor the list wait for it, and the dot stays off until it has been read.

**Not included.**

- An unread dot per community on Groups (design 05), push notifications, and read status kept on the server. These need
  their own decisions (ADR-081 left read status open).
- Activity for members joining or leaving, going to a ride, or SOS.
- An index for this read. It sorts each community's events and announcements together, which is fine at today's
  community sizes. An index on `occurred_at` would be a database change and needs the owner.

**Checks.** HTTP checks cover the documented shape, `no-store`, passing the cursor on, refused queries, the contract
refusing drift, and that a bad cursor fails before any database work. Database checks cover the order across
communities, every kind, untitled rides, archived communities and communities the rider never joined or has left,
cursors from a left community, `mine` for whoever planned, started or ended a ride, a deactivated account, and paging 41
tied items without repeats. App tests cover reading every kind, leaving out unknown kinds, Home's one line per ride, the
seen time and the bell's dot, the Activity list with more pages, opening an announcement, and a failed or empty read.
