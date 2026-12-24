import { BadRequestException, ConflictException, Injectable, NotFoundException, Optional } from "@nestjs/common";

import { PushNotifierService } from "../push/push-notifier.service";
import { RideSignalsService } from "../realtime/ride-signals.service";
import { CommunityAuthorizationService } from "../communities/community-authorization.service";
import { riderDistanceMetres, type DistanceSample } from "./ride-distance";

export type RideLifecycle = Readonly<{ id: string; communityId: string; state: "active" | "completed"; startedAt: string; endedAt: string | null }>;
type RideRow = { id: string; community_id: string; state: "draft" | RideLifecycle["state"]; started_at: Date | null; ended_at: Date | null };

@Injectable()
export class RideLifecycleService {
  constructor(private readonly communities: CommunityAuthorizationService, @Optional() private readonly signals?: RideSignalsService,
    @Optional() private readonly push?: PushNotifierService) {}

  start(authorization: unknown, communityId: unknown, rideId: unknown): Promise<RideLifecycle> {
    return this.transition(authorization, communityId, rideId, "start");
  }

  end(authorization: unknown, communityId: unknown, rideId: unknown): Promise<RideLifecycle> {
    return this.transition(authorization, communityId, rideId, "end");
  }

  private async transition(authorization: unknown, communityId: unknown, rideId: unknown, action: "start" | "end"): Promise<RideLifecycle> {
    let startedBy = undefined as string | undefined;
    const lifecycle = await this.communities.withManagementCapability(authorization, communityId, "manage_rides", async (client, context) => {
      if (typeof rideId !== "string" || rideId.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(rideId)) {
        throw new BadRequestException("Ride id is invalid");
      }
      const result = await client.query<RideRow>(`
        SELECT id, community_id, state, started_at, ended_at FROM rides
        WHERE id = $1 AND community_id = $2 FOR UPDATE
      `, [rideId, context.communityId]);
      let ride = result.rows[0];
      if (!ride) throw new NotFoundException("Ride is unavailable");
      if ((action === "start" && ride.state === "completed") || (action === "end" && ride.state === "draft")) {
        throw new ConflictException("Ride transition is not allowed");
      }
      if (action === "start" && ride.state === "draft") {
        ride = (await client.query<RideRow>(`
          UPDATE rides SET state = 'active', started_at = GREATEST(clock_timestamp(), created_at), started_by = $2
          WHERE id = $1 RETURNING id, community_id, state, started_at, ended_at
        `, [ride.id, context.accountId])).rows[0];
        // "Going" only describes a planned ride (ADR-076); once it starts, riders join it instead.
        await client.query("DELETE FROM ride_going WHERE ride_id = $1", [ride.id]);
        startedBy = context.accountId;
      } else if (action === "end" && ride.state === "active") {
        ride = (await client.query<RideRow>(`
          UPDATE rides SET state = 'completed', ended_at = GREATEST(clock_timestamp(), started_at), ended_by = $2
          WHERE id = $1 RETURNING id, community_id, state, started_at, ended_at
        `, [ride.id, context.accountId])).rows[0];
        await recordDistances(client, ride.id);
      }
      // SQL constraints require a start instant for every non-draft result.
      if (!ride?.started_at || ride.state === "draft") throw new Error("Invalid ride lifecycle result");
      return Object.freeze({ id: ride.id, communityId: ride.community_id, state: ride.state,
        startedAt: ride.started_at.toISOString(), endedAt: ride.ended_at?.toISOString() ?? null });
    });
    this.signals?.emit(lifecycle.id, "ride");
    // Only the start itself: starting a ride that already runs changes nothing.
    if (startedBy) this.push?.notify({ type: "ride_started", communityId: lifecycle.communityId, rideId: lifecycle.id, actorAccountId: startedBy });
    return lifecycle;
  }
}

type Queryable = { query: <T>(text: string, values?: unknown[]) => Promise<{ rows: T[] }> };

/**
 * Measures how far each rider went from the points they shared, once, as the ride ends (ADR-077), in the transaction
 * that ends it. Riders who shared no usable point keep a null distance.
 */
async function recordDistances(client: Queryable, rideId: string) {
  const samples = await client.query<{ account_id: string; latitude: string; longitude: string; accuracy_m: string; captured_at: Date }>(`
    SELECT s.account_id, s.latitude, s.longitude, s.accuracy_m, s.captured_at
    FROM ride_location_samples s
    JOIN ride_participants p ON p.ride_id = s.ride_id AND p.account_id = s.account_id
    WHERE s.ride_id = $1
    ORDER BY s.account_id, s.captured_at, s.sample_id
  `, [rideId]);
  const byRider = new Map<string, DistanceSample[]>();
  for (const row of samples.rows) {
    const list = byRider.get(row.account_id) ?? [];
    list.push({ latitude: Number(row.latitude), longitude: Number(row.longitude), accuracyM: Number(row.accuracy_m), capturedAt: row.captured_at });
    byRider.set(row.account_id, list);
  }
  const riders: string[] = [], metres: number[] = [];
  for (const [accountId, list] of byRider) {
    const distance = riderDistanceMetres(list);
    if (distance === null) continue;
    riders.push(accountId); metres.push(Math.min(distance, 100000000));
  }
  if (!riders.length) return;
  await client.query(`
    UPDATE ride_participants p SET distance_m = measured.metres
    FROM unnest($2::uuid[], $3::int[]) AS measured(account_id, metres)
    WHERE p.ride_id = $1 AND p.account_id = measured.account_id
  `, [rideId, riders, metres]);
}
