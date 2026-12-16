# ADR-072 — Rider and member counts

**Status:** In review. Read-only additions to existing answers. They need no database change, outside service or new
request, and show no rider's identity.

**Decision.** The designs show how many riders are on a ride ("18 joined" on Home and Rides, "18 participants" in Ride
Details, "Live · 18 riders" on the live ride) and how many members a community has ("248 members" in Groups and on the
community page). The server now counts both from the rows it already keeps, and the app shows them where the designs do.

**Ride participants.** Every ride summary (ride lists, ride detail and ride history) gains `participantCount`:

- **Active ride:** the riders on it now. That means joined and not left, still members of the community, with active
  accounts. This is the same rule that picks chat and SOS recipients.
- **Completed ride:** everyone who joined it at any point, counted once each, however often they left and came back.
  Erasure moves a rider's participation to a tombstone account, so it still counts.
- **Draft ride:** 0. A draft cannot be joined yet, so the app shows no count for it and names its community instead. The
  designs' "18 joined" on an upcoming ride would need sign-ups before the start, which rides do not have.

**Community members.** Each community in `GET /v1/me/communities` gains `memberCount`: its members with active accounts,
the caller included. A deactivated member is left out until they recover.

**App.** Ride cards in Rides say "18 joined", with the green tick that already marks a ride the rider joined. Home's
upcoming ride says "You and 17 others joined" when the rider is one of them. Ride Details says "Going · 18 participants". The live ride's top bar says "Live · 18 riders", and its tab reads "Participants (18)";
the tab still lists only riders who share their location, as it says. Groups rows say "248 members", and the community
page says "Private community · 248 members". A community just created has no count in its creation answer, so it shows
the rider's role until the list loads again.

**Not included.** Who the riders and members are (the designs' Participants and Members lists): showing other riders'
names needs the privacy decision OD-14. Sign-ups before a ride starts are also not included.

**Privacy.** Counts are aggregates, shown only to current members who can already read the community's rides.

**Checks.** Database and HTTP checks cover counts on draft, active and completed rides through joins, leaves and
re-joins, and that riders who left, members who were removed and deactivated accounts are left out of live counts but
kept in a completed ride's count. They also cover member counts, and every answer against the OpenAPI document. App
tests cover reading the counts, the wording, and each screen that shows them.
