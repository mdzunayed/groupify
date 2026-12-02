import type { SosQueue } from "./sos-queue-types";

// Android development builds use sos-queue.android.ts. Other platforms have
// no plaintext fallback for a pending emergency request.
export async function openSosQueue(_identityKey: string, _communityId: string, _rideId: string): Promise<SosQueue> {
  throw new Error("Encrypted SOS storage is unavailable on this platform.");
}
export async function clearSosQueueForIdentity(_identityKey: string): Promise<void> {}
