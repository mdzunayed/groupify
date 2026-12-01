import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from "@nestjs/common";
import type { Client } from "pg";

import { CommunityAuthorizationService, type AuthorizedCommunity } from "../communities/community-authorization.service";
import { ActiveRideAuthorizationService, type AuthorizedActiveRide } from "../rides/active-ride-authorization.service";

type ConsentRow = { granted_at: Date; revoked_at: Date | null };
export type LocationConsent = Readonly<{ rideId: string; communityId: string; consented: boolean }>;
export type AuthorizedLocationRide = AuthorizedActiveRide & Readonly<{ consentGrantedAt: Date }>;

function rideIdentifier(value: unknown): asserts value is string {
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Ride id is invalid");
  }
}

@Injectable()
export class LocationConsentService {
  constructor(private readonly communities: CommunityAuthorizationService, private readonly activeRides: ActiveRideAuthorizationService) {}

  get(authorization: unknown, communityId: unknown, rideId: unknown): Promise<LocationConsent> {
    return this.withRide(authorization, communityId, rideId, async (client, context) => {
      const consent = await this.current(client, context);
      return this.result(context, consent?.revoked_at === null);
    });
  }

  set(authorization: unknown, communityId: unknown, rideId: unknown, consented: unknown): Promise<LocationConsent> {
    if (typeof consented !== "boolean") throw new BadRequestException("Location consent is invalid");
    if (consented) {
      return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
        await client.query(`
          INSERT INTO ride_location_consents (ride_id, account_id, granted_at)
          VALUES ($1, $2, clock_timestamp())
          ON CONFLICT (ride_id, account_id) DO UPDATE SET
            granted_at = GREATEST(clock_timestamp(), ride_location_consents.revoked_at), revoked_at = NULL
          WHERE ride_location_consents.revoked_at IS NOT NULL
        `, [context.rideId, context.accountId]);
        return this.result(context, true);
      });
    }
    return this.withRide(authorization, communityId, rideId, async (client, context) => {
      await client.query(`
        UPDATE ride_location_consents SET revoked_at = GREATEST(clock_timestamp(), granted_at)
        WHERE ride_id = $1 AND account_id = $2 AND revoked_at IS NULL
      `, [context.rideId, context.accountId]);
      return this.result(context, false);
    });
  }

  withConsent<T>(authorization: unknown, communityId: unknown, rideId: unknown,
    operation: (client: Client, context: AuthorizedLocationRide) => Promise<T>): Promise<T> {
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const consent = await client.query<ConsentRow>(`
        SELECT granted_at, revoked_at FROM ride_location_consents
        WHERE ride_id = $1 AND account_id = $2 AND revoked_at IS NULL FOR SHARE
      `, [context.rideId, context.accountId]);
      if (!consent.rows[0]) throw new ForbiddenException("Location sharing consent is required");
      return operation(client, Object.freeze({ ...context, consentGrantedAt: consent.rows[0].granted_at }));
    });
  }

  private withRide<T>(authorization: unknown, communityId: unknown, rideId: unknown,
    operation: (client: Client, context: AuthorizedActiveRide) => Promise<T>): Promise<T> {
    return this.communities.withMembership(authorization, communityId, async (client, context: AuthorizedCommunity) => {
      rideIdentifier(rideId);
      const selected = await client.query<{ id: string }>(
        "SELECT id FROM rides WHERE community_id = $1 AND id = $2 FOR SHARE", [context.communityId, rideId]);
      if (!selected.rows[0]) throw new NotFoundException("Ride is unavailable");
      return operation(client, Object.freeze({ ...context, rideId: selected.rows[0].id }));
    });
  }

  private async current(client: Client, context: AuthorizedActiveRide): Promise<ConsentRow | undefined> {
    return (await client.query<ConsentRow>(`
      SELECT granted_at, revoked_at FROM ride_location_consents
      WHERE ride_id = $1 AND account_id = $2
    `, [context.rideId, context.accountId])).rows[0];
  }

  private result(context: AuthorizedActiveRide, consented: boolean): LocationConsent {
    return Object.freeze({ rideId: context.rideId, communityId: context.communityId, consented });
  }
}
