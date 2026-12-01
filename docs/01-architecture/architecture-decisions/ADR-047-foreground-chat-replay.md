# ADR-047: Bounded foreground chat replay

Status: P11 development increment in review on 2026-11-24. This extends the [ordered pending chat queue](ADR-046-multiple-pending-chat-drafts.md) with automatic replay only while the rider has explicitly opened chat, the app is foregrounded, encrypted storage is ready, and a fresh active-ride message read succeeded.

The client retries the oldest exact request key, kind and text. A committed server receipt removes that row; the next queued message becomes eligible after the conversation refreshes. Temporary network or service uncertainty delays the next attempt by 15, 30, 60 and then at most 120 seconds. A current-access or validation rejection stops automatic retries and keeps the encrypted draft for rider review. Cleanup failure after server acceptance also waits before trying the same idempotent key again. Backgrounding or closing chat aborts active requests and stops the retry timer. A rider can still choose a manual retry or discard.

This flow does not run a background service, receive a push notification, guarantee remote delivery, or prove the native lifecycle. The server assigns committed sequence order; local queue order is preserved by waiting for each prior receipt. Retention and completed-ride handling remain open.
