# ADR-042: Development chat receipt HTTP boundary

Status: P11 development increment in review on 2026-11-24. The [explicit recipient ledger](ADR-041-internal-chat-recipient-receipts.md) is available through the [development chat API](../../03-api/development-ride-chat.md) under the same default-off, non-production identity boundary as ride text.

A currently joined active-ride recipient may POST a strict batch of targeted message IDs and a `delivered` or `read` status. Read also records delivery. The operation is atomic and idempotent; a caller cannot supply an account, role or sender selector. A current sender may GET aggregate intended, delivered and read counts for one own message. Other participants receive the same unavailable response as an unknown message. Responses have request correlation and no-store headers.

These endpoints record explicit client claims. The current app does not call them or show counts, so no user-facing delivery claim is made. Even when a client acknowledges, delivered means that client confirmed receipt and read means that client reported a visible view; neither proves a human saw content. Push, offline replay, production identity, completed-ride history and device evidence remain separate work.
