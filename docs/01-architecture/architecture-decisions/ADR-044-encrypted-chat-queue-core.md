# ADR-044: Encrypted Android chat queue core

Status: P11 development increment in review on 2026-11-24. The Android development build already configures SQLCipher through the Expo SQLite plugin for the [location queue](ADR-034-encrypted-foreground-location-queue.md). This adds a separate encrypted chat database and device-only SecureStore key for pending ride messages.

The queue scopes rows to provider identity, community and ride. A row holds the exact UUID request key, kind, text and local creation time needed for a safe retry through the server's idempotent chat command. A matching key and identical content is a no-op; changed content fails. Oldest-first reads, scoped removal and explicit clear are available. The queue caps pending rows at 100 per ride. It refuses storage when SQLCipher is missing, including Expo Go, and has no plaintext fallback. It does not automatically delete pending messages on age, because chat retention and erasure rules remain open.

This increment provides storage only. The rider chat view does not yet enqueue or replay messages, so T089 remains in progress. A subsequent flow must persist before network send, avoid claiming delivery from a queued draft, preserve the exact key on retry, and reconcile server receipts after restart. Physical Android encryption and lifecycle evidence remain open.
