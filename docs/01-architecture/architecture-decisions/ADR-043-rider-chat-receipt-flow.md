# ADR-043: Foreground rider chat receipts

Status: P11 development increment in review on 2026-11-24. This connects the [receipt HTTP boundary](ADR-042-development-chat-receipt-api.md) to the explicit foreground chat view.

Message pages include a server-derived viewer relation. `sender` may inspect an own message's aggregate intended, delivered and read counts. `recipient` is an account targeted when the message was sent, and its chat client acknowledges delivery after receiving that message while foregrounded. `other` is a current participant viewing history without a send-time receipt target. The app sends a read acknowledgement only when the rider presses “Mark displayed messages as read” for currently displayed recipient messages. That action excludes older messages outside the recent window. Acknowledgement requests abort when the chat closes or backgrounds, and uncertain results can be retried because the server operation is idempotent.

The UI describes the counts as client acknowledgements. It does not infer human attention from a server fetch or claim push/device delivery. The current flow has no native device proof, WebSocket/FCM event, durable offline retry, or automatic status refresh. An older message without a recorded recipient snapshot cannot gain one from later reads.
