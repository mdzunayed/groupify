import { BadRequestException, Injectable } from "@nestjs/common";

import { ActiveRideAuthorizationService } from "../rides/active-ride-authorization.service";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Eligible = { account_id: string };
type Position = { account_id: string; latitude: string; longitude: string; accuracy_m: string; captured_at: Date; received_at: Date };

@Injectable()
export class LiveLocationService {
  constructor(private readonly activeRides: ActiveRideAuthorizationService) {}

  page(authorization: unknown, communityId: unknown, rideId: unknown, after: unknown) {
    if (after !== undefined && (typeof after !== "string" || !uuid.test(after))) throw new BadRequestException("Location page is invalid");
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      // Keep participant, membership, account and consent rows stable until the
      // response is committed. Leave/end also serialize through the ride lock.
      const eligible = (await client.query<Eligible>(`
        SELECT p.account_id FROM ride_participants p
        JOIN ride_location_consents c ON c.ride_id = p.ride_id AND c.account_id = p.account_id
        JOIN community_memberships m ON m.community_id = $2 AND m.account_id = p.account_id
        JOIN accounts a ON a.id = p.account_id
        WHERE p.ride_id = $1 AND p.left_at IS NULL AND c.revoked_at IS NULL AND a.state = 'active'
          AND ($3::uuid IS NULL OR p.account_id > $3::uuid)
        ORDER BY p.account_id LIMIT 51
        FOR SHARE OF p, c, m, a
      `, [context.rideId, context.communityId, after ?? null])).rows;
      const page = eligible.slice(0, 50);
      const ids = page.map((row) => row.account_id);
      const samples = ids.length ? (await client.query<Position>(`
        SELECT DISTINCT ON (s.account_id) s.account_id, s.latitude, s.longitude, s.accuracy_m,
          s.captured_at, s.received_at
        FROM ride_location_samples s
        JOIN ride_location_consents c ON c.ride_id = s.ride_id AND c.account_id = s.account_id
        JOIN ride_participants p ON p.ride_id = s.ride_id AND p.account_id = s.account_id
        WHERE s.ride_id = $1 AND s.account_id = ANY($2::uuid[])
          AND s.captured_at >= GREATEST(c.granted_at, p.joined_at)
          AND s.captured_at >= clock_timestamp() - interval '15 minutes'
          AND s.captured_at <= clock_timestamp()
          AND s.received_at >= clock_timestamp() - interval '30 days'
        ORDER BY s.account_id, s.captured_at DESC, s.received_at DESC, s.sample_id DESC
      `, [context.rideId, ids])).rows : [];
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        locations: Object.freeze(samples.map((row) => Object.freeze({ accountId: row.account_id,
          latitude: Number(row.latitude), longitude: Number(row.longitude), accuracyM: Number(row.accuracy_m),
          capturedAt: row.captured_at.toISOString(), receivedAt: row.received_at.toISOString() }))),
        nextCursor: eligible.length > 50 ? page[49].account_id : null });
    });
  }
}
