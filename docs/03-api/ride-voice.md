# Ride voice token

**In review** ([ADR-084](../01-architecture/architecture-decisions/ADR-084-agora-ptt-voice.md)). An Agora token for a ride's
push-to-talk channel. The schema is in [openapi.json](openapi.json) under the `PTT` tag.

`POST /v1/communities/{communityId}/rides/{rideId}/voice/token`

The request needs the bearer session of an active account that is a current participant of the active ride,
`Content-Type: application/json`, no query string, and exactly one key:

```json
{"sessionId": "66666666-6666-4666-8666-666666666666"}
```

`sessionId` is the PTT screen's control session, the same UUID it uses to claim the floor. The answer is `200` with
`Cache-Control: no-store`:

```json
{
  "appId": "<Agora App ID>",
  "channel": "ride-22222222-2222-4222-8222-222222222222",
  "uid": 3735928559,
  "token": "007…",
  "canPublish": true,
  "expiresAt": "2026-12-24T10:10:00.000Z",
  "publishUntil": "2026-12-24T10:00:30.000Z"
}
```

| Field | Meaning |
| --- | --- |
| `channel` | The ride's channel, the same for every participant |
| `uid` | A non-zero 32-bit id derived from the account and session; it is not the account id |
| `token` | Lets this uid join the channel until `expiresAt` (10 minutes) |
| `canPublish` | Whether `sessionId` holds the floor right now; only then does the token let the phone send audio |
| `publishUntil` | When the right to send audio ends (30 seconds), or `null` without one. The speaker asks again every 20 seconds |

Errors use the shared body. 400 means a malformed body or session id. 401 means there is no valid session. 403 or 404 means
the caller is not an active account taking part in an active ride. 415 means the request was not JSON. 503 means the
server has no Agora project configured (`GROUPIFY_AGORA_APP_ID`, `GROUPIFY_AGORA_APP_CERTIFICATE`) or the database cannot
answer; the app then stays floor control only.
