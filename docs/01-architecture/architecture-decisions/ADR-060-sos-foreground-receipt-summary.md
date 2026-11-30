# ADR-060 — Triggerer view of foreground SOS acknowledgments

**Status:** In review. This is app receipt evidence, not alert delivery or human attention.

The rider who triggered an SOS may request its aggregate receipt summary while still an active participant in that active ride. The backend rechecks the active account, current community membership, participation, ride scope and triggerer ID before returning counts. A current manager or other participant does not inherit this read. The response contains the send-time intended-recipient count and the number of those records with a committed foreground app acknowledgement timestamp. It exposes no recipient IDs, location, read status or push result.

The active SOS view shows the counts only after a triggerer requests them and includes the check time. It clears them after a status refresh failure or app backgrounding. The number can remain zero even when another rider saw an alert, or increase without a human reading it. The UI says this explicitly. Background transport, actual recipient notification and physical-device proof remain required for P12.
