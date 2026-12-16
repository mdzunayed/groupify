# ADR-073 — Riders' names and pictures within their community

**Status:** In review. It waits on the owner's answer to "Show riders' names and photos to the rest of their
community?", which was asked on 2026-12-16 with "Yes, within the community" recommended. This record follows that
option. It needs no database change or outside service: it reads the profile rows riders already save.

**Decision.** The designs show who is in a community (06, "Members (248)") and on a ride (09, "Participants (18)"; 10,
the live ride's Participants tab). Until now the app named other riders only by a short code such as "Rider ·3f2a",
because profiles were readable by their owner alone. A rider's display name and picture are now shown to the people who
share a community with them, and to nobody else. The rest of the profile (rider type, vehicle, account details) stays
private.

**Members.** `GET /v1/communities/{communityId}/members` lists a community's members with active accounts, 50 at a
time: Leader first, then Co-leaders, then Members, each group by account id so pages stay stable while names change.
Each entry has the account id, display name (null without saved rider details), current role and a picture digest.
`GET /v1/communities/{communityId}/members/{accountId}/photo` returns that member's picture. Both need current
membership of the same community, and the member must still be a member with an active account. A deactivated member
disappears with their picture until they recover; an erased member's profile is already deleted.

**Ride participants.** `GET /v1/communities/{communityId}/rides/{rideId}/participants` lists a ride's riders under the
same rules as its count (ADR-072): an active ride lists the riders on it now; a completed ride lists everyone who joined
it and is still an active member; a draft lists nobody. Riders who are counted but not named, such as someone who has
since left the community, are only counted in `others`, so the list never names people outside the community. The list
and the count come from one statement, so they agree.

**App.**

- The community page gains a "Members (248)" chip, as in design 06, after Overview, with the Rides and Past chips kept.
  Members show their picture or initial, name, a crown for the Leader and their role, 50 at a time with "More members".
- Ride Details has the designs' tabs: Overview, Participants (18) and Route. The Activity list moved into Overview as
  "Ride Activity", so nothing was removed.
- The live ride names riders in its Participants tab, the rider snackbar on the map and SOS alerts, and lists the riders
  who are not sharing their location under "On this ride" or "Not sharing their location". Chat and push-to-talk name
  the sender and the floor holder.
- A rider learned once stays named while the app is open, so earlier chat messages keep their sender's name after they
  leave the ride. Anyone without saved rider details, or never on the list, keeps the short code.
- Pictures are cached by digest, so an unchanged picture is fetched once and a changed one again.

**Not included.** The designs' Ride Leader card on Ride Details: separate ride leadership is still open (ADR-025), and
calling a rider needs a phone-sharing decision (D8). Announcements (B7) are also not included.

**Privacy.** Only current members of the same community see a name or picture, and only the name and picture. Answers
are `no-store`. If the owner chooses "Only on the same ride", the members routes and the Members chip are removed and
ride lists stay; if "Not yet", the change is not merged.

**Checks.** Database and HTTP checks cover the order and paging of members, pictures, deactivated and removed members,
outsiders, invalid selectors, the participant list of draft, active and completed rides through role changes, leaves,
deactivation and removal, and every JSON answer against the OpenAPI document. App tests cover reading members, the
Members chip, the Participants tab, names on the live ride and in chat, and that a picture is fetched once.
