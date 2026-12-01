# ADR-049 — SOS intended-recipient snapshot

**Status:** In review. This records intended recipients for a committed emergency; it is not a notification transport or delivery receipt.

When an active participant creates a new emergency record, the same transaction records every other rider who is currently joined to that ride, still belongs to its community and has an active account. The query holds share locks on the matching participation, membership and account rows until commit. An exact activation retry returns the prior emergency and leaves its original recipient snapshot intact. The composite foreign keys keep each intended recipient on the same ride as the emergency.

The snapshot has no `delivered_at` or `read_at` fields. Later WebSocket or push attempts must recheck current access before sending, because a rider may leave or lose membership after activation. Recipient intent, transport submission, device receipt and rider acknowledgement are distinct. A public SOS flow must communicate uncertainty honestly, including an offline pending activation and an alert with location marked unavailable when necessary.

The migration refuses rollback while any recipient intent remains. Emergency-history retention and delivery retry details remain open.
