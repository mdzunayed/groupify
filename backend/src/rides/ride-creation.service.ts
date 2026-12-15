import { BadRequestException, ConflictException, Injectable } from "@nestjs/common";

import { CommunityAuthorizationService } from "../communities/community-authorization.service";

export const rideVehicleTypes = Object.freeze(["motorcycle", "bicycle"] as const);
export type RideVehicleType = (typeof rideVehicleTypes)[number];
export const rideTitleMaxLength = 80;
export type CreatedRide = Readonly<{ id: string; communityId: string; mode: "immediate" | "scheduled"; scheduledFor: string | null;
  title: string | null; vehicleType: RideVehicleType | null; state: "draft" }>;
type RideRow = { id: string; community_id: string; mode: CreatedRide["mode"]; scheduled_for: Date | null;
  title: string | null; vehicle_type: RideVehicleType | null; state: "draft" };
type RideIntent = { mode: CreatedRide["mode"]; scheduledFor: string | null; title: string | null; vehicleType: RideVehicleType | null };

/** Optional ride title: NFC, trimmed, 1-80 code points and no control or lone surrogate characters. */
export function rideTitle(value: unknown): string | null {
  if (value === undefined) return null;
  if (typeof value !== "string") throw new BadRequestException("Ride title is invalid");
  const normalized = value.normalize("NFC").trim();
  if (!normalized || Array.from(normalized).length > rideTitleMaxLength || /[\p{Cc}\p{Cs}]/u.test(normalized)) {
    throw new BadRequestException("Ride title is invalid");
  }
  return normalized;
}

function vehicleType(value: unknown): RideVehicleType | null {
  if (value === undefined) return null;
  if (typeof value !== "string" || !(rideVehicleTypes as readonly string[]).includes(value)) throw new BadRequestException("Ride type is invalid");
  return value as RideVehicleType;
}

function intent(input: unknown): RideIntent {
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new BadRequestException("Ride intent is invalid");
  const value = input as Record<string, unknown>;
  const own = Object.keys(value);
  const keys = own.filter((key) => key !== "title" && key !== "vehicleType").sort().join(",");
  const details = { title: own.includes("title") ? rideTitle(value.title) : null,
    vehicleType: own.includes("vehicleType") ? vehicleType(value.vehicleType) : null };
  if (value.mode === "immediate" && keys === "mode") return { mode: "immediate", scheduledFor: null, ...details };
  if (value.mode === "scheduled" && keys === "mode,scheduledFor" && value.scheduledFor instanceof Date &&
      Number.isFinite(value.scheduledFor.getTime()) && value.scheduledFor.getUTCFullYear() >= 1 && value.scheduledFor.getUTCFullYear() <= 9999) {
    return { mode: "scheduled", scheduledFor: value.scheduledFor.toISOString(), ...details };
  }
  throw new BadRequestException("Ride intent is invalid");
}

function created(row: RideRow): CreatedRide {
  return Object.freeze({ id: row.id, communityId: row.community_id, mode: row.mode, scheduledFor: row.scheduled_for?.toISOString() ?? null,
    title: row.title, vehicleType: row.vehicle_type, state: "draft" as const });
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
        const previous = await client.query<RideRow & { intent: Partial<RideIntent> }>(`
          SELECT r.id, r.community_id, r.mode, r.scheduled_for, r.title, r.vehicle_type, q.intent FROM ride_creation_requests q
          JOIN rides r ON r.id = q.ride_id WHERE q.community_id = $1 AND q.account_id = $2 AND q.request_key = $3
        `, [context.communityId, context.accountId, key]);
        const receipt = previous.rows[0];
        if (receipt) {
          // Receipts recorded before titles existed carry no title or type, which matches an untitled intention.
          if (receipt.intent.mode !== value.mode || receipt.intent.scheduledFor !== value.scheduledFor ||
              (receipt.intent.title ?? null) !== value.title || (receipt.intent.vehicleType ?? null) !== value.vehicleType) {
            throw new ConflictException("Ride request key has a different intention");
          }
          return created(receipt);
        }
      }
      const result = await client.query<RideRow>(`
        WITH instant AS MATERIALIZED (SELECT clock_timestamp() AS now)
        INSERT INTO rides (community_id, created_by, mode, scheduled_for, title, vehicle_type, created_at)
        SELECT $1, $2, $3, $4::timestamptz, $5, $6, instant.now FROM instant
        WHERE $3 = 'immediate' OR $4::timestamptz > instant.now
        RETURNING id, community_id, mode, scheduled_for, title, vehicle_type, state
      `, [context.communityId, context.accountId, value.mode, value.scheduledFor, value.title, value.vehicleType]);
      const ride = result.rows[0];
      if (!ride) throw new BadRequestException("Scheduled ride must be in the future");
      if (key) {
        await client.query("INSERT INTO ride_creation_requests (community_id, account_id, request_key, intent, ride_id) VALUES ($1, $2, $3, $4::jsonb, $5)",
          [context.communityId, context.accountId, key, JSON.stringify(value), ride.id]);
      }
      return created(ride);
    });
  }
}
