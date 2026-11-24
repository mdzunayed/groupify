# ADR-037: Internal ordered ride text ledger

Status: P11 development increment in review on 2026-11-24. The approved starter permission lets current active-ride participants exchange text. This increment uses [the active participant boundary](ADR-028-community-ride-workflows.md) and adds no public chat route, notification or receipt claim.

Messages belong to one ride and one current participant. A caller supplies a UUID request key and text of 1–2,000 Unicode characters. Empty or control-laden text and unpaired surrogate code points are rejected. The exact text is stored without display markup. A per-ride PostgreSQL counter assigns a bigint sequence in the same transaction as insertion. A transaction-level advisory lock on ride, sender and request key serializes duplicate retries; an exact retry returns its committed receipt, while changed text conflicts. The counter row serializes distinct sends, making sequence order match committed insertion order without exposing a guess based on wall-clock timestamps.

Only a current participant in an active ride can page the ledger. Pages return up to 50 increasing sequences after a canonical cursor, with the next cursor only when another row exists. A sender who leaves, a removed member, an inactive account or a completed ride loses current chat access through the shared authorization locks. Stored rows remain for later history and deletion policy work. The migration refuses to remove populated messages or counters on downgrade.

The receipt proves only durable server acceptance. Delivery to another connection, device delivery, user read, announcements, offline client queue, push, WebSocket fanout, retention and erasure are separate P11/P13 decisions. Production identity remains unconfigured. An HTTP/app contract will be added separately before users can send messages.

The subsequent development HTTP/app increment is recorded in [ADR-039](ADR-039-development-ride-chat-flow.md).
