# ADR-046: Multiple pending ride chat drafts

Status: P11 development increment in review on 2026-11-24. This extends [durable Android retry](ADR-045-durable-chat-retry.md) so a rider can compose another message while an earlier one is pending.

Each new text or Leader announcement is saved to the encrypted ride queue with a distinct request key before any network send. If the oldest draft has an uncertain server result, later drafts stay behind it and are not sent out of order. The rider view shows the pending count, displays the oldest draft, and keeps the editor available for a new message. A successful exact-key retry removes the oldest row and reveals the next. Discard removes only the oldest row, with a warning that it may already exist on the server. The 100-row per-ride cap from the queue core remains authoritative.

This maintains local order; server commit order still depends on successful retries. The current view requires a rider action to retry each pending message and does not automatically synchronize on reconnection or in the background. Expo Go and other platforms retain only one in-memory pending attempt. Native device and retention evidence remain open.
