import { BadRequestException, ConflictException, Injectable } from "@nestjs/common";
import type { Client } from "pg";

import { ActiveRideAuthorizationService, type AuthorizedActiveRide } from "../rides/active-ride-authorization.service";

type MessageRow = { id: string; sequence: string; sender_account_id: string; body: string; created_at: Date; request_key: string };
export type RideChatMessage = Readonly<{ id: string; sequence: string; senderAccountId: string; body: string; createdAt: string }>;
export type RideChatPage = Readonly<{ rideId: string; communityId: string; messages: readonly RideChatMessage[]; nextCursor: string | null }>;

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
function output(row: MessageRow): RideChatMessage {
  return Object.freeze({ id: row.id, sequence: row.sequence, senderAccountId: row.sender_account_id,
    body: row.body, createdAt: row.created_at.toISOString() });
}

@Injectable()
export class RideChatService {
  constructor(private readonly activeRides: ActiveRideAuthorizationService) {}

  send(authorization: unknown, communityId: unknown, rideId: unknown, requestKey: unknown, body: unknown): Promise<RideChatMessage> {
    const selectedKey = key(requestKey), selectedBody = text(body);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [JSON.stringify([context.rideId, context.accountId, selectedKey])]);
      const prior = (await client.query<MessageRow>(`
        SELECT id, sequence, sender_account_id, request_key, body, created_at FROM ride_chat_messages
        WHERE ride_id = $1 AND sender_account_id = $2 AND request_key = $3
      `, [context.rideId, context.accountId, selectedKey])).rows[0];
      if (prior) {
        if (prior.body !== selectedBody) throw new ConflictException("Chat request key has different text");
        return output(prior);
      }
      const sequence = (await client.query<{ sequence: string }>(`
        INSERT INTO ride_chat_counters AS counter (ride_id, sequence) VALUES ($1, 1)
        ON CONFLICT (ride_id) DO UPDATE SET sequence = counter.sequence + 1
        WHERE counter.sequence < 9223372036854775807
        RETURNING sequence
      `, [context.rideId])).rows[0]?.sequence;
      if (!sequence) throw new ConflictException("Ride chat sequence is exhausted");
      const row = (await client.query<MessageRow>(`
        INSERT INTO ride_chat_messages (ride_id, sequence, sender_account_id, request_key, body)
        VALUES ($1, $2, $3, $4, $5)
        RETURNING id, sequence, sender_account_id, request_key, body, created_at
      `, [context.rideId, sequence, context.accountId, selectedKey, selectedBody])).rows[0];
      if (!row) throw new Error("Chat insert has no receipt");
      return output(row);
    });
  }

  page(authorization: unknown, communityId: unknown, rideId: unknown, after?: unknown): Promise<RideChatPage> {
    const selectedCursor = cursor(after);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client: Client, context: AuthorizedActiveRide) => {
      const rows = (await client.query<MessageRow>(`
        SELECT id, sequence, sender_account_id, request_key, body, created_at FROM ride_chat_messages
        WHERE ride_id = $1 AND sequence > $2 ORDER BY sequence ASC LIMIT 51
      `, [context.rideId, selectedCursor])).rows;
      const page = rows.slice(0, 50).map(output);
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        messages: Object.freeze(page), nextCursor: rows.length > 50 ? page[page.length - 1].sequence : null });
    });
  }

  latest(authorization: unknown, communityId: unknown, rideId: unknown): Promise<RideChatPage> {
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client: Client, context: AuthorizedActiveRide) => {
      const rows = (await client.query<MessageRow>(`
        SELECT id, sequence, sender_account_id, request_key, body, created_at FROM ride_chat_messages
        WHERE ride_id = $1 ORDER BY sequence DESC LIMIT 50
      `, [context.rideId])).rows;
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        messages: Object.freeze(rows.reverse().map(output)), nextCursor: null });
    });
  }
}
