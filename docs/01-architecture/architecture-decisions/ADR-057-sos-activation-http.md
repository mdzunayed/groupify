# ADR-057 — Development SOS activation receipt

**Status:** In review. Foreground status is available; background alert delivery and offline retries are still open.

A current active ride participant may POST one UUID request key to the scoped emergency endpoint. The existing PostgreSQL transaction records the trigger and a snapshot of eligible intended recipients. Retrying the same key returns that record, even if a manager has since resolved it. The response says `deliveryStatus: "unconfirmed"` in all cases. It contains no claim that a recipient app received or displayed the SOS.

The current foreground ride screen polls active status and intended recipients can record a foreground app acknowledgement. Riders outside that screen, backgrounded devices and disconnected riders are not reached by this route. The client must present server acceptance separately from recipient delivery. A rider-facing trigger and encrypted pending retry are subsequent work. Development identity remains disabled by default and unavailable in production while the fixed OTP is used.

The endpoint accepts only JSON with one `requestKey` and no query selectors. It uses the current active-account, community-membership and ride-participation transaction. It returns no linked location in the activation receipt; status reads apply current consent and sample eligibility before showing a last-known point. This increment does not add per-rider SOS frequency limits or an alert transport. Both need review before release.
