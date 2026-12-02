import type { LocationQueue } from "./location-queue-types";

// Android development builds use location-queue.android.ts. Other platforms do
// not collect ride locations and cannot open a plaintext fallback database.
export async function openLocationQueue(_identityKey: string, _communityId: string, _rideId: string): Promise<LocationQueue> {
  throw new Error("Encrypted ride location storage is unavailable on this platform.");
}
export async function clearLocationQueueForIdentity(_identityKey: string): Promise<void> {}
