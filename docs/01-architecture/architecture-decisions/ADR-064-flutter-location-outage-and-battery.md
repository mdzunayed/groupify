# ADR-064 — Flutter location sharing through outages, and battery saving

**Status:** In review. This carries the encrypted location queue ([ADR-034](ADR-034-encrypted-foreground-location-queue.md)) and the
adaptive location hints ([ADR-035](ADR-035-adaptive-foreground-location-policy.md)) into the Flutter app. No backend change, and
still foreground only: sharing stops when the live ride screen closes or the app leaves the foreground.

**Saved before it is sent.** After the rider taps Share, location permission is given and the server records ride consent, each
location the app will send is first written to the platform's encrypted key store, scoped to the signed-in account, community and
ride (`groupify.location.v1.<account>.<community>.<ride>`). On Android the value is encrypted with keys held in the Android
Keystore; on iOS it is a Keychain item readable after first unlock on this device only, the same store as the pending SOS
([ADR-062](ADR-062-flutter-sos-flow.md)). A row holds exactly what is sent: the sample UUID, the capture time in UTC
milliseconds, latitude and longitude rounded to 6 decimals and accuracy to 2, so a repeat passes the server's idempotency check
and the server keeps one copy. Rows are sent oldest first, one at a time, and removed after a receipt. If a row cannot be
written, nothing is sent and sharing stops. At most 2,000 rows wait per ride; a full queue stops sharing rather than dropping a
point. Rows older than 30 days, and rows this version cannot read, are removed when the queue is opened. The key store replaces
ADR-034's SQLCipher database: the queue stays small, because collection pauses during an outage, and one store serves SOS and
location.

**Spacing.** The device delivers readings more often than the group needs (on iPhone every 10 m, with no time interval). The
app saves at most one location every 9 seconds at full accuracy and one every 55 seconds while saving battery; readings in between
only move the rider's own marker.

**Outage.** A network failure, a 5xx answer or a 429 pauses sharing: the location watch stops, the rows stay, and the oldest row is
tried again with its own sample id every 15 seconds, or at once with **Try now**, for at most 5 minutes from the first failure.
ADR-034 retried network and temporary server failures; a 429 is included because it also asks the client to wait. The card says
how many locations wait. When every row has a receipt, the watch starts again at full accuracy and sharing carries on. This
differs from the Expo screen, which stopped sharing once a paused queue was sent: the rider did not ask to stop and the consent
still stands. After 5 minutes, and on Stop, a move to the background, leaving the screen, or leaving or ending the ride, the
rows are deleted and consent is revoked; when either cannot be confirmed, the card says which and offers Retry. Any other refusal
(session ended, no access, invalid, conflict) stops sharing, deletes the rows and revokes consent.

**Interrupted session.** A crash or a forced close can leave rows behind. The next explicit start for the same ride reads them
first. When the server reports that consent was withdrawn since, they are deleted unsent, because the server would refuse them
and the rider has not agreed to share them again; otherwise they are sent before new locations. A leftover row that the server
now refuses as invalid or conflicting is dropped, so an old point cannot stop the new session. A refused location permission
deletes the ride's rows. Deactivating the account, or finding its session revoked, deletes the account's rows with its other data
on the phone.

**Web preview.** A browser cannot keep the rows encrypted, so the web build keeps them in memory only while the live screen is
open and the card says they wait "on this page", as for the SOS key in ADR-062.

**Battery saving.** As ADR-035: every start uses full accuracy (high accuracy and a 10 m distance filter; a 10-second interval on
Android). Three consecutive credible readings at 0.5 m/s or slower with accuracy within 50 m switch to medium accuracy (Android
balanced power, iOS about 100 m), a 60-second interval on Android and no distance filter. One credible reading of 3 m/s or more,
or two in a row of 2 m/s or more, switch back. After 3 minutes saving, a full-accuracy watch checks for movement, and a 60-second
guard stops an immediate return. Missing, negative or very uncertain (over 200 m) readings never lower accuracy. The reading
that shows the rider stopped is still sent. A new watch starts only after the previous one has ended, because the location
plugin hands back its existing stream, with the earlier settings, while it still has a listener. A fresh reading is asked for
after a minute without one in both profiles, so a rider who stands still stays current for the group. The card says when it is
saving battery. The values are review defaults, not measured battery results.

**Open.** Physical-device evidence of the Keystore and Keychain rows, the real reading cadence and battery use in both profiles,
and how often iPhone delivers readings at medium accuracy while standing still.
