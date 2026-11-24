import type { RideChatMessage } from "./rides-api";

export type PendingChatMessage = Readonly<{
  requestKey: string;
  kind: RideChatMessage["kind"];
  text: string;
  createdAt: string;
}>;

export type ChatQueue = Readonly<{
  add(message: PendingChatMessage): Promise<number>;
  first(): Promise<PendingChatMessage | null>;
  remove(requestKey: string): Promise<number>;
  clear(): Promise<void>;
  count(): Promise<number>;
}>;
