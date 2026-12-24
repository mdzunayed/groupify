# Ride events WebSocket

**In review** ([ADR-082](../01-architecture/architecture-decisions/ADR-082-ride-signals-websocket.md)). Served in every
environment on the API's own HTTP server unless `GROUPIFY_WS_ENABLED=false`. The development diagnostic socket is
described separately in [development-websocket.md](development-websocket.md).

## Connecting

`GET /v1/events` with `Upgrade: websocket` and exactly one `Authorization: Bearer <session token>` header. The URL must
match exactly; query, cookie and subprotocol credentials are refused. The session and an active account are checked
before HTTP 101. Failed upgrades answer with the shared JSON error body: 401 without a valid session, 403 for an inactive
account, 404 for another path, 400 for a subprotocol, 429 when the account already has five sockets, 503 when the check
could not run. After the upgrade the server sends:

```json
{"event":"connected","requestId":"<uuid>","data":{"status":"ok"}}
```

Every frame has exactly `event`, `requestId` and `data`. The server pings every 25 s and closes a socket that missed the
last ping.

## Client requests

Text frames of at most 8192 bytes, one JSON object each, handled in order (at most eight waiting).

| Request | Answer |
| --- | --- |
| `{"event":"subscribe","communityId":"<uuid>","rideId":"<uuid>"}` | `subscribed` with `{"rideId"}`, or `subscribe_failed` with `{"rideId","status"}` |
| `{"event":"unsubscribe","rideId":"<uuid>"}` | `unsubscribed` with `{"rideId"}` |

`subscribe_failed` statuses match the ride's HTTP reads: 400, 403 (not a participant), 404 (no such ride), 409 (ride not
active), 429 (four rides already followed on this socket), 503. Subscribing to a followed ride again answers `subscribed`.

Binary frames close with 1003, malformed JSON with 1007, unknown or malformed requests with 1008, oversized frames with
1009. A session that is no longer valid closes the socket with 1008.

## Server hints

```json
{"event":"ride_changed","requestId":"<uuid>","data":{"rideId":"<uuid>","topics":["chat","speaker"]}}
```

Topics come in the order `chat`, `locations`, `sos`, `speaker`, `ride` and mean:

| Topic | Sent after |
| --- | --- |
| `chat` | a new message or announcement |
| `locations` | a new location sample (at most every 5 s per ride) |
| `sos` | an SOS raised, acknowledged as shown, or resolved |
| `speaker` | the floor claimed or given back |
| `ride` | a rider joined or left, or the ride started or ended |

A hint holds no ride data: refetch over HTTP. When a `ride` hint or the 60-second check finds the rider no longer takes
part, the server sends `unsubscribed` with `{"rideId","status"}` and stops hinting that ride.
