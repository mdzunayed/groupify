import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";

import { CommunityAuthorizationService } from "../communities/community-authorization.service";

type RideRow = { id: string; community_id: string; mode: "immediate" | "scheduled"; scheduled_for: Date | null;
  state: "draft" | "active" | "completed"; created_at: Date; started_at: Date | null; ended_at: Date | null; joined: boolean };
export type RideSummary = Readonly<{ id: string; communityId: string; mode: RideRow["mode"]; scheduledFor: string | null;
  state: RideRow["state"]; createdAt: string; startedAt: string | null; endedAt: string | null; joined: boolean }>;
const columns = `r.id, r.community_id, r.mode, r.scheduled_for, r.state, r.created_at, r.started_at, r.ended_at,
  (r.state = 'active' AND EXISTS (SELECT 1 FROM ride_participants p WHERE p.ride_id = r.id AND p.account_id = $2 AND p.left_at IS NULL)) AS joined`;

function uuid(value: unknown): asserts value is string {
  if (typeof value !== "string" || value.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Ride selection is invalid");
  }
}
function summary(row: RideRow): RideSummary {
  return Object.freeze({ id: row.id, communityId: row.community_id, mode: row.mode, scheduledFor: row.scheduled_for?.toISOString() ?? null,
    state: row.state, createdAt: row.created_at.toISOString(), startedAt: row.started_at?.toISOString() ?? null,
    endedAt: row.ended_at?.toISOString() ?? null, joined: row.joined });
}

@Injectable()
export class RideQueryService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  list(authorization: unknown, communityId: unknown, after?: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (after !== undefined) uuid(after);
      const result = await client.query<RideRow>(`
        SELECT ${columns} FROM rides r WHERE r.community_id = $1 AND
        ($3::uuid IS NULL OR (r.created_at, r.id) < (SELECT created_at, id FROM rides WHERE community_id = $1 AND id = $3))
        ORDER BY r.created_at DESC, r.id DESC LIMIT 51
      `, [context.communityId, context.accountId, after ?? null]);
      const rides = Object.freeze(result.rows.slice(0, 50).map(summary));
      return Object.freeze({ role: context.role, rides, nextCursor: result.rows.length > 50 ? rides[49].id : null });
    });
  }

  get(authorization: unknown, communityId: unknown, rideId: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      uuid(rideId);
      const result = await client.query<RideRow>(`SELECT ${columns} FROM rides r WHERE r.community_id = $1 AND r.id = $3`,
        [context.communityId, context.accountId, rideId]);
      if (!result.rows[0]) throw new NotFoundException("Ride is unavailable");
      return Object.freeze({ role: context.role, ride: summary(result.rows[0]) });
    });
  }
}
