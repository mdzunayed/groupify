import { clearChatQueueForIdentity } from "./chat-queue";
import { clearLocationQueueForIdentity } from "./location-queue";
import { clearSosQueueForIdentity } from "./sos-queue";

/** Each delete is idempotent. A failed later step leaves the durable marker in
 * SecureStore so the next launch repeats all three deletes. */
export async function clearAccountQueues(accountId: string): Promise<void> {
  await clearLocationQueueForIdentity(accountId);
  await clearChatQueueForIdentity(accountId);
  await clearSosQueueForIdentity(accountId);
}
