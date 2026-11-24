# Internal ride text ledger

`RideChatService.send` and `page` are internal Nest providers; there is no chat controller yet. Both reuse current active account, community membership, active ride and joined participation checks, holding those locks through the message transaction.

`ride_chat_counters` has one row per ride. A successful new send increments it and inserts one `ride_chat_messages` row with the same sequence in a single transaction. The database enforces ride and sender foreign keys, unique per-ride sequence, unique sender request key and bounded nonblank text. The service additionally rejects control characters and malformed Unicode. An exact request-key retry returns the original message ID, sequence and creation time. Different text under one key conflicts. An absent or oversized cursor is rejected; `page` returns at most 50 messages and a next cursor only when another committed row exists.

Messages include an internal sender account ID, exact body, sequence and server creation time. They do not include profile data, delivery/read state or notification evidence. A left participant cannot page messages during an inactive ride; completed ride history is a separate contract. Database rows are retained until a reviewed retention and erasure policy is implemented. A populated downgrade refuses history loss.
