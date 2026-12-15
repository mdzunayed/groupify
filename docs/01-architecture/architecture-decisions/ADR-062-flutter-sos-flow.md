# ADR-062 — Flutter SOS flow and pending SOS storage

**Status:** In review. This carries [ADR-058](ADR-058-android-sos-queue.md) into the Flutter app and adds the SOS Activated
screen (design 12). No backend change.

**Pending SOS.** After a deliberate confirmation, the app writes one row to the platform's encrypted key store before sending:
the UUID request key and the creation time, scoped to the signed-in account, community and ride. On Android the value is
encrypted with keys held in the Android Keystore; on iOS it is a Keychain item readable after first unlock on this device only.
The app sends only after the write succeeds and removes the row after a validated activation receipt
(`deliveryStatus: "unconfirmed"`, same ride). A network, unavailable, rate-limited or unclear response keeps the row and retries
with the same key every 10 seconds while the live ride screen is open and in the foreground, and immediately when the screen
reopens. Authorization, ride-state and invalid-request refusals pause automatic retry and keep the row; the rider can try again
or stop sending, which removes the row and says an earlier try may still have reached the server. If the write fails, nothing is
sent. If the store cannot be read, the SOS button explains that SOS is unavailable on the phone. If the row cannot be removed
after a receipt, the next screen open sends the same key, receives the same record and removes it. The row holds no location
or text.

**Web preview.** A browser cannot keep the row encrypted (the available web storage keeps its key beside the data), so the web
build keeps the pending key in memory only and writes nothing to browser storage. It still sends through the same idempotent
route with the same retry rules, and the confirmation and status screens tell the rider to keep the page open until it is sent.
This differs from ADR-058, which showed an unavailable notice on platforms without encrypted storage; the web build is the
development preview, and refusing to send there would hide the flow without making phones safer.

**Status shown.** The SOS Activated screen shows only confirmed facts: the server record and its time; "Shown on N of M riders'
apps" from the triggerer-only acknowledgement summary ([ADR-060](ADR-060-sos-foreground-receipt-summary.md)), fetched while the
screen is open, labelled with its check time and cleared on a failed check or backgrounding; and the attached last-known point
or "Location unavailable" from the active status read ([ADR-054](ADR-054-sos-status-last-known-point.md)). No line claims that a
Leader was alerted, because no API reports which recipients acknowledged. The bottom button reads "Close" (owner decision D7):
the SOS stays active until a Leader or Co-leader resolves it. The confirmation and the SOS screen both say it is not an
emergency call.

**Live ride.** The live ride screen polls the active SOS read every 10 seconds while open and foregrounded
([ADR-053](ADR-053-active-sos-status-read.md)), clears it when backgrounded or after a failed check, and shows a failed check
differently from an empty one. Records marked `recipient` are acknowledged once per screen session
([ADR-056](ADR-056-sos-foreground-acknowledgement.md)); a failed acknowledgement is retried with the next check. Other riders'
SOS with a last-known point appear on the map. A current Leader or Co-leader can resolve an SOS after a confirmation
([ADR-055](ADR-055-sos-resolution-http.md)); an unclear result keeps the record visible and requires a fresh check before
another try.

**Open.** Physical-device evidence of the Keystore and Keychain storage, background delivery and push alerts, a Leader
acknowledgement signal, the expiry of pending rows for rides that can no longer be opened, and the rider's own "I'm safe"
(OD-18) remain separate work.
