import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from "@nestjs/common";
import type { Client } from "pg";

import { CommunityAuthorizationService, type AuthorizedCommunity } from "../communities/community-authorization.service";

export type AuthorizedActiveRide = AuthorizedCommunity & Readonly<{ rideId: string }>;

@Injectable()
export class ActiveRideAuthorizationService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  withParticipant<T>(authorization: unknown, communityId: unknown, rideId: unknown,
    operation: (client: Client, context: AuthorizedActiveRide) => Promise<T>): Promise<T> {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (typeof rideId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(rideId)) {
        throw new BadRequestException("Ride id is invalid");
      }
      const ride = (await client.query<{ id: string; state: string }>(
        "SELECT id, state FROM rides WHERE community_id = $1 AND id = $2 FOR SHARE", [context.communityId, rideId])).rows[0];
      if (!ride) throw new NotFoundException("Ride is unavailable");
      if (ride.state !== "active") throw new ConflictException("Active ride access is unavailable");
      const participation = (await client.query<{ account_id: string }>(`
        SELECT account_id FROM ride_participants WHERE ride_id = $1 AND account_id = $2 AND left_at IS NULL FOR SHARE
      `, [ride.id, context.accountId])).rows[0];
      if (!participation) throw new ForbiddenException("Ride participation is required");
      return operation(client, Object.freeze({ ...context, rideId: ride.id }));
    });
  }
}
