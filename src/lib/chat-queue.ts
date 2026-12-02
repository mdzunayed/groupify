import type { ChatQueue } from "./chat-queue-types";

// Android development builds use chat-queue.android.ts. Other platforms do
// not open a plaintext fallback database for private ride conversations.
export async function openChatQueue(_identityKey: string, _communityId: string, _rideId: string): Promise<ChatQueue> {
  throw new Error("Encrypted ride chat storage is unavailable on this platform.");
}
export async function clearChatQueueForIdentity(_identityKey: string): Promise<void> {}
