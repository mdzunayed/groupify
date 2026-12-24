import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, Optional } from "@nestjs/common";
import type { Client } from "pg";

import { PushNotifierService } from "../push/push-notifier.service";
import { RideSignalsService } from "../realtime/ride-signals.service";
import { ActiveRideAuthorizationService, type AuthorizedActiveRide } from "../rides/active-ride-authorization.service";

type MessageKind = "text" | "announcement";
type MessageRow = { id: string; sequence: string; sender_account_id: string; body: string; kind: MessageKind; created_at: Date;
  request_key: string; receipt_account_id?: string | null };
export type RideChatMessage = Readonly<{ id: string; sequence: string; senderAccountId: string; kind: MessageKind;
  viewerRelation: "sender" | "recipient" | "other"; body: string; createdAt: string }>;
export type RideChatPage = Readonly<{ rideId: string; communityId: string; messages: readonly RideChatMessage[]; nextCursor: string | null }>;
export type RideChatReceiptSummary = Readonly<{ messageId: string; intendedRecipients: number; deliveredRecipients: number; readRecipients: number }>;

function key(value: unknown): string {
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Chat request key is invalid");
  }
  return value.toLowerCase();
}
function text(value: unknown): string {
  if (typeof value !== "string" || value.trim().length === 0 || [...value].length > 2000) {
    throw new BadRequestException("Chat text is invalid");
  }
  for (const part of value) {
    const point = part.codePointAt(0)!;
    if ((point < 32 && point !== 9 && point !== 10) || point === 127 || (point >= 0xd800 && point <= 0xdfff)) {
      throw new BadRequestException("Chat text is invalid");
    }
  }
  return value;
}
function cursor(value: unknown): string {
  if (value === undefined) return "0";
  if (typeof value !== "string" || value.length > 19 || !/^(0|[1-9][0-9]*)$/.test(value) || BigInt(value) > 9223372036854775807n) {
    throw new BadRequestException("Chat cursor is invalid");
  }
  return value;
}
function output(row: MessageRow, accountId: string): RideChatMessage {
  return Object.freeze({ id: row.id, sequence: row.sequence, senderAccountId: row.sender_account_id,
    kind: row.kind, viewerRelation: row.sender_account_id === accountId ? "sender" :
      row.receipt_account_id === accountId ? "recipient" : "other", body: row.body,
    createdAt: row.created_at.toISOString() });
}
function messageIds(value: unknown): string[] {
  if (!Array.isArray(value) || value.length < 1 || value.length > 50 ||
      value.some((item) => typeof item !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(item))) {
    throw new BadRequestException("Chat receipt message IDs are invalid");
  }
  const ids = value.map((item: string) => item.toLowerCase());
  if (new Set(ids).size !== ids.length) throw new BadRequestException("Chat receipt message IDs are invalid");
  return ids;
}

@Injectable()
export class RideChatService {
  constructor(private readonly activeRides: ActiveRideAuthorizationService, @Optional() private readonly signals?: RideSignalsService,
    @Optional() private readonly push?: PushNotifierService) {}

  send(authorization: unknown, communityId: unknown, rideId: unknown, requestKey: unknown, body: unknown): Promise<RideChatMessage> {
    return this.write(authorization, communityId, rideId, requestKey, body, "text");
  }

  announce(authorization: unknown, communityId: unknown, rideId: unknown, requestKey: unknown, body: unknown): Promise<RideChatMessage> {
    return this.write(authorization, communityId, rideId, requestKey, body, "announcement");
  }

  private async write(authorization: unknown, communityId: unknown, rideId: unknown, requestKey: unknown,
    body: unknown, kind: MessageKind): Promise<RideChatMessage> {
    const selectedKey = key(requestKey), selectedBody = text(body);
    let created = undefined as AuthorizedActiveRide | undefined;
    const message = await this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      if (kind === "announcement" && context.role !== "Leader") throw new ForbiddenException("Announcement requires current Leader role");
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [JSON.stringify([context.rideId, context.accountId, selectedKey])]);
      const prior = (await client.query<MessageRow>(`
        SELECT id, sequence, sender_account_id, request_key, body, kind, created_at FROM ride_chat_messages
        WHERE ride_id = $1 AND sender_account_id = $2 AND request_key = $3
      `, [context.rideId, context.accountId, selectedKey])).rows[0];
      if (prior) {
        if (prior.body !== selectedBody || prior.kind !== kind) throw new ConflictException("Chat request key has different content");
        return output(prior, context.accountId);
      }
      const sequence = (await client.query<{ sequence: string }>(`
        INSERT INTO ride_chat_counters AS counter (ride_id, sequence) VALUES ($1, 1)
        ON CONFLICT (ride_id) DO UPDATE SET sequence = counter.sequence + 1
        WHERE counter.sequence < 9223372036854775807
        RETURNING sequence
      `, [context.rideId])).rows[0]?.sequence;
      if (!sequence) throw new ConflictException("Ride chat sequence is exhausted");
      const row = (await client.query<MessageRow>(`
        INSERT INTO ride_chat_messages (ride_id, sequence, sender_account_id, request_key, body, kind)
        VALUES ($1, $2, $3, $4, $5, $6)
        RETURNING id, sequence, sender_account_id, request_key, body, kind, created_at
      `, [context.rideId, sequence, context.accountId, selectedKey, selectedBody, kind])).rows[0];
      if (!row) throw new Error("Chat insert has no receipt");
      await client.query(`
        INSERT INTO ride_chat_recipients (ride_id, sequence, account_id)
        SELECT $1, $2, participant.account_id FROM ride_participants AS participant
        JOIN community_memberships AS membership ON membership.community_id = $3 AND membership.account_id = participant.account_id
        JOIN accounts AS account ON account.id = participant.account_id AND account.state = 'active'
        WHERE participant.ride_id = $1 AND participant.left_at IS NULL AND participant.account_id <> $4
      `, [context.rideId, sequence, context.communityId, context.accountId]);
      created = context;
      return output(row, context.accountId);
    });
    // After commit, and only for a new message: a retried request key changes nothing.
    if (created) {
      this.signals?.emit(created.rideId, "chat");
      this.push?.notify({ type: "chat", communityId: created.communityId, rideId: created.rideId, actorAccountId: created.accountId });
    }
    return message;
  }

  page(authorization: unknown, communityId: unknown, rideId: unknown, after?: unknown): Promise<RideChatPage> {
    const selectedCursor = cursor(after);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client: Client, context: AuthorizedActiveRide) => {
      const rows = (await client.query<MessageRow>(`
        SELECT message.id, message.sequence, message.sender_account_id, message.request_key, message.body,
          message.kind, message.created_at, recipient.account_id AS receipt_account_id
        FROM ride_chat_messages AS message
        LEFT JOIN ride_chat_recipients AS recipient ON recipient.ride_id = message.ride_id AND
          recipient.sequence = message.sequence AND recipient.account_id = $3
        WHERE message.ride_id = $1 AND message.sequence > $2 ORDER BY message.sequence ASC LIMIT 51
      `, [context.rideId, selectedCursor, context.accountId])).rows;
      const page = rows.slice(0, 50).map((row) => output(row, context.accountId));
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        messages: Object.freeze(page), nextCursor: rows.length > 50 ? page[page.length - 1].sequence : null });
    });
  }

  latest(authorization: unknown, communityId: unknown, rideId: unknown): Promise<RideChatPage> {
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client: Client, context: AuthorizedActiveRide) => {
      const rows = (await client.query<MessageRow>(`
        SELECT message.id, message.sequence, message.sender_account_id, message.request_key, message.body,
          message.kind, message.created_at, recipient.account_id AS receipt_account_id
        FROM ride_chat_messages AS message
        LEFT JOIN ride_chat_recipients AS recipient ON recipient.ride_id = message.ride_id AND
          recipient.sequence = message.sequence AND recipient.account_id = $2
        WHERE message.ride_id = $1 ORDER BY message.sequence DESC LIMIT 50
      `, [context.rideId, context.accountId])).rows;
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        messages: Object.freeze(rows.reverse().map((row) => output(row, context.accountId))), nextCursor: null });
    });
  }

  acknowledge(authorization: unknown, communityId: unknown, rideId: unknown, ids: unknown,
    status: unknown): Promise<Readonly<{ messageIds: readonly string[]; status: "delivered" | "read" }>> {
    const selected = messageIds(ids);
    if (status !== "delivered" && status !== "read") throw new BadRequestException("Chat receipt status is invalid");
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const result = await client.query(`
        UPDATE ride_chat_recipients AS recipient SET
          delivered_at = COALESCE(recipient.delivered_at, clock_timestamp()),
          read_at = CASE WHEN $4 = 'read' THEN COALESCE(recipient.read_at, clock_timestamp()) ELSE recipient.read_at END
        FROM ride_chat_messages AS message
        WHERE recipient.ride_id = $1 AND recipient.account_id = $2 AND
          message.ride_id = recipient.ride_id AND message.sequence = recipient.sequence AND message.id = ANY($3::uuid[])
      `, [context.rideId, context.accountId, selected, status]);
      if (result.rowCount !== selected.length) throw new NotFoundException("Chat receipt target is unavailable");
      return Object.freeze({ messageIds: Object.freeze(selected), status });
    });
  }

  receiptSummary(authorization: unknown, communityId: unknown, rideId: unknown, messageId: unknown): Promise<RideChatReceiptSummary> {
    const selected = messageIds([messageId])[0];
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const row = (await client.query<{ id: string; intended: string; delivered: string; read: string }>(`
        SELECT message.id, count(recipient.account_id)::text AS intended,
          count(recipient.delivered_at)::text AS delivered, count(recipient.read_at)::text AS read
        FROM ride_chat_messages AS message
        LEFT JOIN ride_chat_recipients AS recipient ON recipient.ride_id = message.ride_id AND recipient.sequence = message.sequence
        WHERE message.ride_id = $1 AND message.id = $2 AND message.sender_account_id = $3
        GROUP BY message.id
      `, [context.rideId, selected, context.accountId])).rows[0];
      if (!row) throw new NotFoundException("Chat receipt target is unavailable");
      return Object.freeze({ messageId: row.id, intendedRecipients: Number(row.intended),
        deliveredRecipients: Number(row.delivered), readRecipients: Number(row.read) });
    });
  }
}
