# ADR-082 — Ride change hints over WebSocket

**Status:** In review. On 2026-12-24 the owner chose "WebSocket + FCM" for faster updates. This record covers the
WebSocket half, which uses no outside service; [ADR-083](ADR-083-fcm-push-notifications.md) covers notifications when the
app is closed. No database change.

**Problem.** The app polled for everything on a live ride: the floor every 2 s, chat and SOS every 10 s, positions every
15 s. A message or an interruption took up to that long to appear, and most polls came back with nothing new.

**Decision.** The backend serves a WebSocket at `/v1/events` in every environment (off with `GROUPIFY_WS_ENABLED=false`).
A signed-in rider subscribes to an active ride they take part in, and the server then sends a *hint* whenever something
on that ride commits: `{"event":"ride_changed","data":{"rideId":…,"topics":["chat"]}}`, with the topics `chat`,
`locations`, `sos`, `speaker` and `ride`. A hint carries no message, position or name. The app answers it by refetching
over the existing HTTP reads, which keep checking access as before. See the [protocol](../../03-api/websocket.md).

- **Authorization.** The bearer session goes in the Authorization header only, and is checked before the upgrade. Each
  subscription is checked with the same rule as the ride's chat, positions, SOS and floor reads: an active participant of
  an active ride in a current community. Participation is checked again every 60 s and after every `ride` hint (join,
  leave, start, end); a rider who no longer takes part gets `unsubscribed` and no more hints. An ended session closes the
  socket.
- **After commit.** Services emit after their transaction commits, and only for a real change: a retried chat or SOS request
  key, an unchanged release, or a duplicate location sample sends nothing.
- **Limits.** 8 KB frames, four rides per socket, five sockets per account (429 at upgrade), eight queued requests per
  socket, a ping every 25 s with dead sockets dropped. Hints in one turn of the event loop are merged. Location hints keep
  a 5 s gap per ride, since every sharing rider sends a point about every 10 s. Chat receipts send no hint: they would make
  every phone refetch chat once for each reader of each message, and the sender's counts still refresh with the next poll.
- **One process.** Fan-out is in memory (`RideSignalsService`), which fits the single backend process planned for hosting
  ([ADR-003](ADR-003-hosting.md)). Several processes would publish hints through the Redis the backend already has.
  A production reverse proxy must pass WebSocket upgrades.

**App.** One socket per signed-in session, opened only while a screen follows a ride and closed on sign out
(`lib/live/ride_signals.dart`). It reconnects after 2, 4, 8… up to 60 s. Each new subscription hints every topic once, so
whatever changed while it was disconnected is fetched. While hints arrive, chat and positions poll every 60 s instead of
10–15 s and the PTT floor every 10 s instead of 2 s; SOS keeps its 10 s loop because the loop also retries an unsent SOS.
Browsers cannot send an Authorization header on a WebSocket, so the web app keeps polling.

**Consequences.** Chat, SOS, positions and the floor change on screen about as soon as they commit, with less mobile data
than polling. Polling remains the safety net, so a lost hint or a dropped socket only delays a change to the old poll
interval. The development diagnostic socket (`/v1/development/events`) is unchanged.
