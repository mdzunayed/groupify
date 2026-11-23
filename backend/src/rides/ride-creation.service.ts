import { BadRequestException, ConflictException, Injectable } from "@nestjs/common";

import { CommunityAuthorizationService } from "../communities/community-authorization.service";

export type CreatedRide = Readonly<{ id: string; communityId: string; mode: "immediate" | "scheduled"; scheduledFor: string | null; state: "draft" }>;
type RideRow = { id: string; community_id: string; mode: CreatedRide["mode"]; scheduled_for: Date | null; state: "draft" };

function intent(input: unknown): { mode: CreatedRide["mode"]; scheduledFor: string | null } {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new BadRequestException("Ride intent is invalid");
  const value = input as Record<string, unknown>;
  const keys = Object.keys(value).sort().join(",");
  if (value.mode === "immediate" && keys === "mode") return { mode: "immediate", scheduledFor: null };
  if (value.mode === "scheduled" && keys === "mode,scheduledFor" && value.scheduledFor instanceof Date &&
      Number.isFinite(value.scheduledFor.getTime()) && value.scheduledFor.getUTCFullYear() >= 1 && value.scheduledFor.getUTCFullYear() <= 9999) {
    return { mode: "scheduled", scheduledFor: value.scheduledFor.toISOString() };
  }
  throw new BadRequestException("Ride intent is invalid");
}

@Injectable()
export class RideCreationService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  async create(authorization: unknown, communityId: unknown, input: unknown, requestKey?: unknown): Promise<CreatedRide> {
    return this.communities.withManagementCapability(authorization, communityId, "manage_rides", async (client, context) => {
      const value = intent(input);
      let key: string | undefined;
      if (requestKey !== undefined) {
        if (typeof requestKey !== "string" || requestKey.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestKey)) {
          throw new BadRequestException("Ride request key is invalid");
        }
        key = requestKey.toLowerCase();
        // Serializing this actor/community/key makes replay and initial insertion one transaction.
        await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [JSON.stringify([context.communityId, context.accountId, key])]);
        const previous = await client.query<RideRow & { intent: typeof value }>(`
          SELECT r.id, r.community_id, r.mode, r.scheduled_for, q.intent FROM ride_creation_requests q
          JOIN rides r ON r.id = q.ride_id WHERE q.community_id = $1 AND q.account_id = $2 AND q.request_key = $3
        `, [context.communityId, context.accountId, key]);
        const receipt = previous.rows[0];
        if (receipt) {
          if (receipt.intent.mode !== value.mode || receipt.intent.scheduledFor !== value.scheduledFor) {
            throw new ConflictException("Ride request key has a different intention");
          }
          return Object.freeze({ id: receipt.id, communityId: receipt.community_id, mode: receipt.mode,
            scheduledFor: receipt.scheduled_for?.toISOString() ?? null, state: "draft" as const });
        }
      }
      const result = await client.query<RideRow>(`
        WITH instant AS MATERIALIZED (SELECT clock_timestamp() AS now)
        INSERT INTO rides (community_id, created_by, mode, scheduled_for, created_at)
        SELECT $1, $2, $3, $4::timestamptz, instant.now FROM instant
        WHERE $3 = 'immediate' OR $4::timestamptz > instant.now
        RETURNING id, community_id, mode, scheduled_for, state
      `, [context.communityId, context.accountId, value.mode, value.scheduledFor]);
      const ride = result.rows[0];
      if (!ride) throw new BadRequestException("Scheduled ride must be in the future");
      if (key) {
        await client.query("INSERT INTO ride_creation_requests (community_id, account_id, request_key, intent, ride_id) VALUES ($1, $2, $3, $4::jsonb, $5)",
          [context.communityId, context.accountId, key, JSON.stringify(value), ride.id]);
      }
      return Object.freeze({ id: ride.id, communityId: ride.community_id, mode: ride.mode,
        scheduledFor: ride.scheduled_for?.toISOString() ?? null, state: ride.state });
    });
  }
}
