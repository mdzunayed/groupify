# ADR-083 — Notifications through Firebase Cloud Messaging

**Status:** In review. On 2026-12-24 the owner chose "WebSocket + FCM": Firebase Cloud Messaging for notifications while
Groupify is closed, alongside the ride change hints of [ADR-082](ADR-082-ride-signals-websocket.md). FCM has no charge for
sending. The answer approved one new table, `push_devices`. Nothing is sent until the owner creates the Firebase project
and configures the server and the app; until then the app and backend behave as before.

**What riders get.**

| Event | Who | How |
| --- | --- | --- |
| An SOS is raised | the ride's other current participants | high priority, Android channel "SOS alerts", title "SOS on <ride>" |
| A ride starts | the community's other current members | normal priority, channel "Rides", "<ride> in <community> has started." |
| A chat message or announcement | the ride's other current participants | normal priority, channel "Ride chat", at most one per rider and ride every 2 minutes, replacing the last one |

A notification carries the ride's title and community name, which every recipient can already see, and the ids of the ride
and community, so a tap opens the live ride (SOS, chat) or Ride Details (start). It never carries a message, a location or
a rider's name. An SOS notification is sent once, when the SOS is first recorded; a retried request key sends nothing.
The SOS screen's "Not proof of delivery" wording stands: Firebase accepting a notification does not mean a rider saw it.

**Start notifications go to all members.** The plan said "members going or joined", but "Going" is cleared in the same
transaction that starts the ride and immediate rides have no "Going" list, so after the start there is nobody to choose
from. Telling every current member (except whoever started it) matches who may join the ride.

**Storage.** `push_devices` holds each phone's FCM registration token, the account and the platform (`android`, `ios`).
A token belongs to one account: signing in as someone else on the same phone moves it. An account keeps its ten phones
seen most recently. Rows go when the rider signs out (the app unregisters with the session before revoking it), when the
account is deactivated or erased, and when Firebase answers that the token is unregistered. A session that ends elsewhere
cannot unregister, so the app then deletes its local FCM token; Firebase refuses it and the server forgets it at the next
send. Rollback refuses a table with rows. See the [API](../../03-api/push-devices.md).

**Server.** `FcmSender` calls the FCM HTTP v1 API with a service account: it signs the OAuth assertion with `node:crypto`,
so there is no new dependency. `GROUPIFY_FCM_PROJECT_ID` and `GROUPIFY_FCM_SERVICE_ACCOUNT_FILE` (a path to the JSON key,
kept on the server, never in the repository or the app) configure it. Services notify after their transaction commits;
delivery runs in the background, eight sends at a time, and never fails or slows the rider's request. Only answers about
the token itself (`UNREGISTERED`, an invalid `message.token`) forget a token, so a mistake in a message cannot wipe every
phone. The chat limit is kept in memory, which fits one backend process.

**App.** `firebase_core` and `firebase_messaging`, set up from four `--dart-define` values (`GROUPIFY_FIREBASE_API_KEY`,
`_APP_ID`, `_PROJECT_ID`, `_SENDER_ID`): client identifiers that ship inside the app like the map key; restrict the API key
in Google Cloud. No `google-services.json` is committed. Without them, or on the web, the app asks for nothing. After sign
in it asks for notification permission once (Android 13+, iOS), registers the token and registers it again when Firebase
changes it. Android channels are created in `MainActivity`, so riders can silence chat and keep SOS. Firebase's newer
installation-ID registration is opt-in and turns the token API off; the app keeps registration tokens until the backend
moves to installation IDs.

**Consequences.** Riders hear about an SOS, a start or a message with the app closed. Google receives the ride title,
community name and ids in each notification, and each phone's token. Phones without Google Play services get no
notifications and the app still works. iOS also needs an APNs key uploaded to the Firebase project.
