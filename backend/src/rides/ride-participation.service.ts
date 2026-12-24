import { BadRequestException, ConflictException, Injectable, NotFoundException, Optional } from "@nestjs/common";

import { RideSignalsService } from "../realtime/ride-signals.service";
import { CommunityAuthorizationService } from "../communities/community-authorization.service";
import { participantCount } from "./ride-query.service";

@Injectable()
export class RideParticipationService {
  constructor(private readonly communities: CommunityAuthorizationService, @Optional() private readonly signals?: RideSignalsService) {}

  join(authorization: unknown, communityId: unknown, rideId: unknown) {
    return this.change(authorization, communityId, rideId, true);
  }

  leave(authorization: unknown, communityId: unknown, rideId: unknown) {
    return this.change(authorization, communityId, rideId, false);
  }

  /**
   * Marks or clears this member as going to a planned ride (ADR-076). It is idempotent, grants nothing, and is only for a
   * ride that has not started; the answer comes with the ride's new count from the same transaction.
   */
  going(authorization: unknown, communityId: unknown, rideId: unknown, going: boolean) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (typeof rideId !== "string" || rideId.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(rideId)) {
        throw new BadRequestException("Ride id is invalid");
      }
      // Shares the row lock with starting the ride, so an answer never lands on a ride that has just started.
      const selected = await client.query<{ id: string; state: string }>("SELECT id, state FROM rides WHERE community_id = $1 AND id = $2 FOR SHARE",
        [context.communityId, rideId]);
      const ride = selected.rows[0];
      if (!ride) throw new NotFoundException("Ride is unavailable");
      if (ride.state !== "draft") throw new ConflictException("Going applies to planned rides only");
      if (going) {
        await client.query("INSERT INTO ride_going (ride_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING", [ride.id, context.accountId]);
      } else {
        await client.query("DELETE FROM ride_going WHERE ride_id = $1 AND account_id = $2", [ride.id, context.accountId]);
      }
      const counted = await client.query<{ participant_count: number }>(`SELECT ${participantCount} AS participant_count FROM rides r WHERE r.id = $1`,
        [ride.id]);
      return Object.freeze({ id: ride.id, communityId: context.communityId, going, participantCount: counted.rows[0].participant_count });
    });
  }

  private async change(authorization: unknown, communityId: unknown, rideId: unknown, joining: boolean) {
    const changed = await this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (typeof rideId !== "string" || rideId.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(rideId)) {
        throw new BadRequestException("Ride id is invalid");
      }
      const selected = await client.query<{ id: string; state: string }>("SELECT id, state FROM rides WHERE community_id = $1 AND id = $2 FOR UPDATE",
        [context.communityId, rideId]);
      const ride = selected.rows[0];
      if (!ride) throw new NotFoundException("Ride is unavailable");
      if (ride.state !== "active") throw new ConflictException("Ride participation requires an active ride");
      if (joining) {
        await client.query(`
          WITH instant AS MATERIALIZED (SELECT clock_timestamp() AS now)
          INSERT INTO ride_participants (ride_id, account_id, first_joined_at, joined_at)
          SELECT $1, $2, now, now FROM instant
          ON CONFLICT (ride_id, account_id) DO UPDATE SET
            joined_at = GREATEST(EXCLUDED.joined_at, ride_participants.left_at), left_at = NULL
          WHERE ride_participants.left_at IS NOT NULL
        `, [ride.id, context.accountId]);
      } else {
        await client.query("UPDATE ride_participants SET left_at = GREATEST(clock_timestamp(), joined_at) WHERE ride_id = $1 AND account_id = $2 AND left_at IS NULL",
          [ride.id, context.accountId]);
      }
      return Object.freeze({ id: ride.id, communityId: context.communityId, joined: joining, role: context.role });
    });
    this.signals?.emit(changed.id, "ride");
    return changed;
  }
}
