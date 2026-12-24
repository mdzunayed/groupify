# Push devices

**In review** ([ADR-083](../01-architecture/architecture-decisions/ADR-083-fcm-push-notifications.md)). The phone that
receives notifications while Groupify is closed. The schema is in [openapi.json](openapi.json) under the `Push` tag.

Both requests need the bearer session of an active account, `Content-Type: application/json`, no query string, and
exactly the keys shown. Both answer `204` with `Cache-Control: no-store` and no body.

| Request | Body | Effect |
| --- | --- | --- |
| `PUT /v1/me/push-device` | `{"token":"<FCM registration token>","platform":"android"}` | Registers the token for the caller, moving it from any other account; keeps the caller's ten phones seen most recently |
| `DELETE /v1/me/push-device` | `{"token":"<FCM registration token>"}` | Forgets the token for the caller; another account's token is left alone |

`token` is 1–4096 characters of `A–Z a–z 0–9 : _ . -`; `platform` is `android` or `ios`. Errors use the shared body: 400 for
a malformed body, 401 without a valid session, 403 for an inactive account, 415 without JSON, 503 when the database cannot
answer.

Registering works whether or not the server has a Firebase project configured; nothing is sent without one.
