# ADR-065 — Flutter ride chat messages kept until the server confirms them

**Status:** In review. This carries the encrypted chat queue ([ADR-044](ADR-044-encrypted-chat-queue-core.md)), durable retry
([ADR-045](ADR-045-durable-chat-retry.md)), several waiting messages ([ADR-046](ADR-046-multiple-pending-chat-drafts.md)) and
bounded foreground replay ([ADR-047](ADR-047-foreground-chat-replay.md)) into the Flutter app. No backend change.

**Saved before it is sent.** A message or Leader announcement is written to the platform's encrypted key store before it is
sent, scoped to the signed-in account, community and ride (`groupify.chat.v1.<account>.<community>.<ride>`). On Android the
value is encrypted with keys held in the Android Keystore; on iOS it is a Keychain item readable after first unlock on this
device only, the same store as the pending SOS and waiting locations ([ADR-062](ADR-062-flutter-sos-flow.md),
[ADR-064](ADR-064-flutter-location-outage-and-battery.md)). A row holds the UUID request key, the kind, the exact text (checked
against the server's text rules) and the time it was written. A message is only sent once the store confirmed the write. If the
row cannot be written, nothing is sent, the list is written again without it, and the text goes back to the composer with the
reason. If the store cannot be read, sending pauses, and the chat says so and offers Retry. At
most 100 messages wait per ride; the composer refuses more until some are sent or discarded. Rows this version cannot read are
removed. As in ADR-044, rows are not deleted for their age, because retention rules for unsent chat are still open.

**Order.** Only the oldest waiting message is sent. Later ones wait behind it and say so, so the group sees them in the order
they were written. After the server's receipt the row is removed and the next message is sent at once. A message is never
shown as sent before that receipt.

**Retry.** A network failure, a 5xx, a 429 or an unexpected answer keeps the message with its key ("Not confirmed"). While chat
is open in the foreground and the latest read of the conversation succeeded, the oldest message is tried again after 15, 30 and
60 seconds and then every 120 seconds; opening chat again tries at once. A refusal (no access, ride no longer active, text not
accepted, session ended) holds the message with the reason and stops automatic tries until the rider retries, discards it or
opens chat again. The rider can retry the oldest message or discard any waiting one at any time; for one that had an unclear
try, the chat says discarding does not unsend it if it already arrived. Closing chat or leaving the foreground stops the
polling and the retries; a send already under way finishes. Nothing is sent in the background.

**After a restart.** When the live ride screen opens, it reads the ride's waiting messages, so its chat entries say how many
are unsent. They are sent once the rider opens chat and the conversation loads.

**Ride closed.** When the ride ends, or the rider leaves it or is no longer on it, the waiting messages can no longer be sent,
so they are deleted from the phone. The leave and end confirmations say how many will be deleted, and the closed ride card and
closed chat say how many were. Closing the account, or finding its session revoked, deletes them with the account's other data
on the phone.

**Web preview.** A browser cannot keep the rows encrypted, so the web build keeps unsent messages in memory only, for as long as
the page is open, and the chat says so.

**Open.** Physical-device evidence of the Keystore and Keychain rows, sending in the background or on reconnection without chat
open, and retention rules for unsent messages.
