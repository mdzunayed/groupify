# ADR-045: Durable foreground chat retry

Status: P11 development increment in review on 2026-11-24. This connects the [encrypted Android queue](ADR-044-encrypted-chat-queue-core.md) to the [foreground chat view](ADR-039-development-ride-chat-flow.md).

In an Android development build with SQLCipher, the app stores the exact request key, message kind, text and creation time before making a network send. If storage fails, the send is blocked and the editor keeps the text. An uncertain send keeps the encrypted draft. Opening chat after a component or app restart restores the oldest pending draft and offers an explicit exact-key retry. A server receipt is followed by scoped local removal; if removal is uncertain, retrying the same key reconciles it safely. Discard deletes the local row and warns that an earlier server send may already exist. Leaving the chat or backgrounding aborts the current request. Expo Go and other platforms keep only the existing in-memory retry and do not claim durable storage.

The current UI handles one pending draft at a time and requires a rider retry action. The database can hold multiple rows, but foreground automatic replay, multi-message composition while one is pending, cross-session status reconciliation, retention/erasure rules and physical Android evidence remain separate work. A queued draft is never presented as delivered or read.
