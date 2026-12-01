export type PendingSos = Readonly<{ requestKey: string; createdAt: string }>;

export type SosQueue = Readonly<{
  pending(): Promise<PendingSos | null>;
  add(value: PendingSos): Promise<void>;
  remove(requestKey: string): Promise<void>;
}>;
