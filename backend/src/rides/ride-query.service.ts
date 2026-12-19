import { BadRequestException, Injectable, NotFoundException, ServiceUnavailableException } from "@nestjs/common";

import { CommunityAuthorizationService } from "../communities/community-authorization.service";
import { memberOutput, roleRank, type MemberRow } from "../communities/community-members.service";
import type { RideVehicleType } from "./ride-creation.service";

export type RideRow = { id: string; community_id: string; mode: "immediate" | "scheduled"; scheduled_for: Date | null;
  title: string | null; vehicle_type: RideVehicleType | null; state: "draft" | "active" | "completed"; created_at: Date; started_at: Date | null; ended_at: Date | null; joined: boolean;
  going: boolean; participant_count: number };
export type HistoryRow = RideRow & { destination: { latitude: number; longitude: number; name?: string } | null; breakpoint_count: number;
  distance_m: number | null };
export type RideSummary = Readonly<{ id: string; communityId: string; mode: RideRow["mode"]; scheduledFor: string | null;
  title: string | null; vehicleType: RideVehicleType | null; state: RideRow["state"]; createdAt: string; startedAt: string | null; endedAt: string | null; joined: boolean;
  going: boolean; participantCount: number }>;
export type RideHistoryEntry = Readonly<{ ride: RideSummary; durationSeconds: number; destination: HistoryRow["destination"]; breakpointCount: number;
  distanceMeters: number | null }>;
export type StatisticsRow = { completed_rides: string; total_duration_seconds: string; latest_ended_at: Date | null; measured_rides: string;
  total_distance_m: string };
// participantCount: on an active ride, the riders on it now (joined and not left, still members, with active accounts, as
// chat and SOS recipients are chosen); on a completed ride, everyone who joined it; on a planned ride, which cannot be
// joined yet, the members who said they are going (ADR-076), under the active-ride rule.
export const participantCount = `(CASE r.state
    WHEN 'active' THEN (SELECT COUNT(*) FROM ride_participants counted
      JOIN community_memberships cm ON cm.community_id = r.community_id AND cm.account_id = counted.account_id
      JOIN accounts a ON a.id = counted.account_id AND a.state = 'active'
      WHERE counted.ride_id = r.id AND counted.left_at IS NULL)
    WHEN 'completed' THEN (SELECT COUNT(*) FROM ride_participants counted WHERE counted.ride_id = r.id)
    ELSE (SELECT COUNT(*) FROM ride_going counted
      JOIN community_memberships cm ON cm.community_id = r.community_id AND cm.account_id = counted.account_id
      JOIN accounts a ON a.id = counted.account_id AND a.state = 'active'
      WHERE counted.ride_id = r.id) END)::int`;
/** The columns of a ride summary for the viewer whose account id is the parameter `account`, such as "$2". */
export const rideColumns = (account: string) => `r.id, r.community_id, r.mode, r.scheduled_for, r.title, r.vehicle_type, r.state, r.created_at, r.started_at, r.ended_at,
  (r.state = 'active' AND EXISTS (SELECT 1 FROM ride_participants p WHERE p.ride_id = r.id AND p.account_id = ${account} AND p.left_at IS NULL)) AS joined,
  (r.state = 'draft' AND EXISTS (SELECT 1 FROM ride_going g WHERE g.ride_id = r.id AND g.account_id = ${account})) AS going,
  ${participantCount} AS participant_count`;
const columns = rideColumns("$2");
/** The columns a history entry adds to the ride summary, for the rider's `ride_participants` row aliased `p`. */
export const historyColumns = `r.route_plan->'destination' AS destination,
  jsonb_array_length(r.route_plan->'breakpoints')::int AS breakpoint_count, p.distance_m`;
/** The statistics columns over completed rides `r` joined to the rider's `ride_participants` rows `p`. */
export const statisticsColumns = `COUNT(*)::text AS completed_rides,
  COALESCE(SUM(GREATEST(0, FLOOR(EXTRACT(EPOCH FROM
    (date_trunc('milliseconds', r.ended_at) - date_trunc('milliseconds', r.started_at)))))), 0)::text AS total_duration_seconds,
  MAX(r.ended_at) AS latest_ended_at,
  COUNT(p.distance_m)::text AS measured_rides, COALESCE(SUM(p.distance_m), 0)::text AS total_distance_m`;
const listedParticipants = 1000;

function uuid(value: unknown): asserts value is string {
  if (typeof value !== "string" || value.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Ride selection is invalid");
  }
}
export function summary(row: RideRow): RideSummary {
  return Object.freeze({ id: row.id, communityId: row.community_id, mode: row.mode, scheduledFor: row.scheduled_for?.toISOString() ?? null,
    title: row.title, vehicleType: row.vehicle_type, state: row.state, createdAt: row.created_at.toISOString(), startedAt: row.started_at?.toISOString() ?? null,
    endedAt: row.ended_at?.toISOString() ?? null, joined: row.joined, going: row.going, participantCount: row.participant_count });
}
export function historyEntry(row: HistoryRow): RideHistoryEntry {
  return Object.freeze({
    ride: summary(row), durationSeconds: Math.max(0, Math.floor((row.ended_at!.getTime() - row.started_at!.getTime()) / 1000)),
    destination: row.destination, breakpointCount: row.breakpoint_count, distanceMeters: row.distance_m,
  });
}
export function statisticsOutput(row: StatisticsRow) {
  const count = BigInt(row.completed_rides), duration = BigInt(row.total_duration_seconds);
  const measured = BigInt(row.measured_rides), distance = BigInt(row.total_distance_m);
  if ([count, duration, measured, distance].some((value) => value > BigInt(Number.MAX_SAFE_INTEGER))) {
    throw new ServiceUnavailableException("Ride statistics are unavailable");
  }
  return Object.freeze({ completedRides: Number(count), totalDurationSeconds: Number(duration),
    latestRideAt: row.latest_ended_at?.toISOString() ?? null, measuredRides: Number(measured), totalDistanceMeters: Number(distance) });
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

  /**
   * The riders of one ride, named for the rest of their community (ADR-073). An active ride lists the riders on it now, as
   * its count does; a completed ride lists everyone who joined it and is still an active member. Anyone counted but not
   * listed, such as a rider who has since left the community, is only counted in `others`. A planned ride lists the
   * members going to it (ADR-076).
   * `plannedBy` is the member who created the ride, shown as its Ride Leader (ADR-074); it is a label only and grants
   * nothing, and it is null once they are no longer an active member.
   */
  participants(authorization: unknown, communityId: unknown, rideId: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      uuid(rideId);
      // One statement, so the list and the count come from the same moment.
      type PlannerRow = { planner_id: string | null; planner_role: MemberRow["role"] | null; planner_name: string | null; planner_photo: string | null };
      const result = await client.query<{ state: RideRow["state"]; participant_count: number } & PlannerRow & Partial<MemberRow>>(`
        SELECT r.state, ${participantCount} AS participant_count, listed.account_id, listed.role, listed.display_name, listed.photo_digest,
          planner.account_id AS planner_id, planner.role AS planner_role, planner.display_name AS planner_name, planner.photo_digest AS planner_photo
        FROM rides r
        LEFT JOIN LATERAL (
          SELECT m.account_id, m.role, profile.display_name, photo.digest AS photo_digest
          FROM community_memberships m
          JOIN accounts a ON a.id = m.account_id AND a.state = 'active'
          LEFT JOIN rider_profiles profile ON profile.account_id = m.account_id
          LEFT JOIN rider_profile_photos photo ON photo.account_id = m.account_id
          WHERE m.community_id = r.community_id AND m.account_id = r.created_by
        ) planner ON true
        LEFT JOIN LATERAL (
          SELECT p.account_id, m.role, profile.display_name, photo.digest AS photo_digest, p.first_joined_at
          FROM (
            SELECT joined.account_id, joined.first_joined_at FROM ride_participants joined
            WHERE joined.ride_id = r.id AND (r.state = 'completed' OR (r.state = 'active' AND joined.left_at IS NULL))
            UNION ALL
            SELECT going.account_id, going.created_at FROM ride_going going WHERE going.ride_id = r.id AND r.state = 'draft'
          ) p
          JOIN community_memberships m ON m.community_id = r.community_id AND m.account_id = p.account_id
          JOIN accounts a ON a.id = p.account_id AND a.state = 'active'
          LEFT JOIN rider_profiles profile ON profile.account_id = p.account_id
          LEFT JOIN rider_profile_photos photo ON photo.account_id = p.account_id
          ORDER BY ${roleRank("m.role")}, p.first_joined_at, p.account_id
          LIMIT ${listedParticipants}
        ) listed ON true
        WHERE r.community_id = $1 AND r.id = $2
        ORDER BY ${roleRank("listed.role")}, listed.first_joined_at, listed.account_id
      `, [context.communityId, rideId]);
      if (!result.rows[0]) throw new NotFoundException("Ride is unavailable");
      const participants = Object.freeze(result.rows.filter((row): row is typeof row & MemberRow => row.account_id != null).map(memberOutput));
      const first = result.rows[0];
      const plannedBy = first.planner_id === null ? null : memberOutput({ account_id: first.planner_id, role: first.planner_role!,
        display_name: first.planner_name, photo_digest: first.planner_photo });
      return Object.freeze({ participants, others: Math.max(0, first.participant_count - participants.length), plannedBy });
    });
  }

  history(authorization: unknown, communityId: unknown, after?: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (after !== undefined) uuid(after);
      const result = await client.query<HistoryRow>(`
        SELECT ${columns}, ${historyColumns}
        FROM rides r
        JOIN ride_participants p ON p.ride_id = r.id AND p.account_id = $2
        WHERE r.community_id = $1 AND r.state = 'completed'
          AND ($3::uuid IS NULL OR (r.ended_at, r.id) < (
            SELECT cursor.ended_at, cursor.id FROM rides cursor
            JOIN ride_participants cp ON cp.ride_id = cursor.id AND cp.account_id = $2
            WHERE cursor.community_id = $1 AND cursor.state = 'completed' AND cursor.id = $3))
        ORDER BY r.ended_at DESC, r.id DESC LIMIT 51
      `, [context.communityId, context.accountId, after ?? null]);
      const rides: readonly RideHistoryEntry[] = Object.freeze(result.rows.slice(0, 50).map(historyEntry));
      return Object.freeze({ role: context.role, rides, nextCursor: result.rows.length > 50 ? rides[49].ride.id : null });
    });
  }

  statistics(authorization: unknown, communityId: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      const result = await client.query<StatisticsRow>(`
        SELECT ${statisticsColumns}
        FROM rides r JOIN ride_participants p ON p.ride_id = r.id AND p.account_id = $2
        WHERE r.community_id = $1 AND r.state = 'completed'
      `, [context.communityId, context.accountId]);
      return statisticsOutput(result.rows[0]);
    });
  }
}
