import { Global, Injectable, Logger, Module, type OnModuleDestroy } from "@nestjs/common";

import { accountTransaction } from "../accounts/account-store";
import { FcmSender, type PushMessage } from "./fcm-sender";

/** What happened. Each notice names the ride and the rider who caused it, who is never notified about it. */
export type PushNotice = Readonly<{ type: "sos" | "ride_started" | "chat"; communityId: string; rideId: string; actorAccountId: string }>;

type Recipient = { token: string; account_id: string; title: string | null; community_name: string };

/** Shortest gap between two chat notifications for one rider on one ride. */
export const chatGapMs = 2 * 60 * 1000;
const parallelSends = 8;

/** Reads the phones to notify. Replaceable in checks. */
export type RecipientSource = (notice: PushNotice) => Promise<readonly Recipient[]>;
/** Forgets tokens Firebase no longer accepts. Replaceable in checks. */
export type TokenRemover = (tokens: readonly string[]) => Promise<void>;

const participantsSql = `
  SELECT d.token, d.account_id, r.title, c.name AS community_name
  FROM rides r
  JOIN communities c ON c.id = r.community_id AND c.archived_at IS NULL
  JOIN ride_participants p ON p.ride_id = r.id AND p.left_at IS NULL
  JOIN community_memberships m ON m.community_id = r.community_id AND m.account_id = p.account_id
  JOIN accounts a ON a.id = p.account_id AND a.state = 'active'
  JOIN push_devices d ON d.account_id = p.account_id
  WHERE r.id = $1 AND r.community_id = $2 AND r.state = 'active' AND p.account_id <> $3`;
const membersSql = `
  SELECT d.token, d.account_id, r.title, c.name AS community_name
  FROM rides r
  JOIN communities c ON c.id = r.community_id AND c.archived_at IS NULL
  JOIN community_memberships m ON m.community_id = r.community_id
  JOIN accounts a ON a.id = m.account_id AND a.state = 'active'
  JOIN push_devices d ON d.account_id = m.account_id
  WHERE r.id = $1 AND r.community_id = $2 AND r.state = 'active' AND m.account_id <> $3`;

export const databaseRecipients: RecipientSource = (notice) => accountTransaction(async (client) =>
  (await client.query<Recipient>(notice.type === "ride_started" ? membersSql : participantsSql,
    [notice.rideId, notice.communityId, notice.actorAccountId])).rows);
const databaseRemover: TokenRemover = (tokens) => accountTransaction(async (client) => {
  await client.query("DELETE FROM push_devices WHERE token = ANY($1::text[])", [tokens]);
});

/**
 * Tells riders whose app may be closed about an SOS, a ride starting or a new chat message (ADR-083). Callers notify
 * after their transaction commits; delivery runs in the background, is best effort, and never fails the rider's request.
 * Notifications carry the ride's title and community name, which every recipient can already see, and never a message,
 * a location or a rider's name.
 */
@Injectable()
export class PushNotifierService implements OnModuleDestroy {
  private readonly logger = new Logger("Push");
  private readonly lastChat = new Map<string, number>();
  private readonly running = new Set<Promise<void>>();
  private warnedUnconfigured = false;

  constructor(private readonly sender: FcmSender, private readonly recipients: RecipientSource = databaseRecipients,
    private readonly removeTokens: TokenRemover = databaseRemover, private readonly now: () => number = Date.now) {}

  notify(notice: PushNotice): void {
    if (!this.sender.configured) {
      if (!this.warnedUnconfigured) {
        this.warnedUnconfigured = true;
        this.logger.log({ event: "push_disabled", reason: "not_configured" });
      }
      return;
    }
    const job = this.deliver(notice).catch(() => {
      this.logger.warn({ event: "push_failed", type: notice.type });
    });
    this.running.add(job);
    void job.finally(() => this.running.delete(job));
  }

  /** Waits for notifications on their way. For checks and shutdown. */
  async settle(): Promise<void> {
    await Promise.all([...this.running]);
  }

  private async deliver(notice: PushNotice) {
    let rows = await this.recipients(notice);
    if (notice.type === "chat") rows = this.throttle(notice.rideId, rows);
    const messages = rows.map((row) => this.message(notice, row));
    const invalid: string[] = [];
    let failed = 0;
    for (let start = 0; start < messages.length; start += parallelSends) {
      const batch = messages.slice(start, start + parallelSends);
      const results = await Promise.all(batch.map((message) => this.sender.send(message)));
      results.forEach((result, index) => {
        if (result === "invalid_token") invalid.push(batch[index].token);
        if (result === "failed") failed += 1;
      });
    }
    if (invalid.length > 0) await this.removeTokens(invalid);
    if (failed > 0) this.logger.warn({ event: "push_partly_failed", type: notice.type, failed, total: messages.length });
  }

  /** One chat notification per rider and ride every two minutes: a busy chat must not buzz a pocket constantly. */
  private throttle(rideId: string, rows: readonly Recipient[]): Recipient[] {
    const now = this.now();
    if (this.lastChat.size > 10_000) {
      for (const [key, at] of this.lastChat) if (now - at >= chatGapMs) this.lastChat.delete(key);
    }
    const allowed = new Set<string>();
    for (const row of rows) {
      const key = `${rideId}:${row.account_id}`;
      if (allowed.has(row.account_id)) continue;
      const last = this.lastChat.get(key);
      if (last !== undefined && now - last < chatGapMs) continue;
      allowed.add(row.account_id);
      this.lastChat.set(key, now);
    }
    return rows.filter((row) => allowed.has(row.account_id));
  }

  private message(notice: PushNotice, row: Recipient): PushMessage {
    const ride = row.title?.trim() || "your ride";
    const data = { type: notice.type, communityId: notice.communityId, rideId: notice.rideId };
    switch (notice.type) {
      case "sos":
        return { token: row.token, title: `SOS on ${ride}`, body: "A rider on this ride needs help. Open Groupify.", data,
          channel: "sos", urgent: true };
      case "ride_started":
        return { token: row.token, title: "Ride started", body: `${row.title?.trim() || "A ride"} in ${row.community_name} has started.`,
          data, channel: "rides", urgent: false };
      case "chat":
        return { token: row.token, title: "New message", body: `New message on ${ride}.`, data, channel: "chat", urgent: false,
          collapseKey: `chat-${notice.rideId}` };
    }
  }

  async onModuleDestroy() {
    await this.settle();
  }
}

/** Available everywhere, so ride, chat and SOS services can notify without importing each other. */
@Global()
@Module({
  providers: [
    { provide: FcmSender, useFactory: () => FcmSender.fromEnvironment() },
    { provide: PushNotifierService, useFactory: (sender: FcmSender) => new PushNotifierService(sender), inject: [FcmSender] },
  ],
  exports: [PushNotifierService],
})
export class PushNotifierModule {}
