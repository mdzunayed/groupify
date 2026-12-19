import { BadRequestException, Injectable } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import {
  historyColumns, historyEntry, rideColumns, statisticsColumns, statisticsOutput, summary,
  type HistoryRow, type RideHistoryEntry, type RideRow, type RideSummary, type StatisticsRow,
} from "./ride-query.service";

type CommunityRole = "Leader" | "Co-leader" | "Member";
type CommunityColumns = { community_name: string; community_role: CommunityRole };
/** The community a ride belongs to, with the rider's role in it, so the app can open the ride without another read. */
export type RideCommunity = Readonly<{ id: string; name: string; role: CommunityRole }>;
export type MyRide = Readonly<{ ride: RideSummary; community: RideCommunity }>;
export type MyRideHistoryEntry = RideHistoryEntry & Readonly<{ community: RideCommunity }>;

// The rides of every community the rider belongs to now (ADR-080), as each community's own list shows them to a
// member: an archived community, or one the rider has left, adds nothing.
const memberships = `JOIN community_memberships m ON m.community_id = r.community_id AND m.account_id = $1
  JOIN communities c ON c.id = r.community_id AND c.archived_at IS NULL`;
const communityColumns = "c.name AS community_name, m.role AS community_role";
const pageSize = 50;

// Live rides first, the latest started first; then planned rides, the soonest first. A ride is planned for its scheduled
// time, or for when it was created when it starts right away. The cursor ride is placed by the same order as it is now,
// so a ride that started or ended between pages still places the next page; the app drops a ride it already shows.
const upcomingOrder = (ride: string) => `(${ride}.state <> 'active'),
  (CASE WHEN ${ride}.state = 'active' THEN -EXTRACT(EPOCH FROM ${ride}.started_at)
    ELSE EXTRACT(EPOCH FROM COALESCE(${ride}.scheduled_for, ${ride}.created_at)) END), ${ride}.id`;

function cursor(value: unknown): string | null {
  if (value === undefined) return null;
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Ride selection is invalid");
  }
  return value;
}

function community(row: CommunityColumns & { community_id: string }): RideCommunity {
  return Object.freeze({ id: row.community_id, name: row.community_name, role: row.community_role });
}

/**
 * The rider's rides across all their communities (ADR-080), for the Rides tab, Home and Profile. Each read is one
 * statement, so it sees one moment; it needs only an active account, and membership comes from the statement itself.
 */
@Injectable()
export class MyRidesService {
  constructor(private readonly accounts: AccountAuthorizationService) {}

  /** Live and planned rides in the rider's communities, live first, then planned rides soonest first. */
  async upcoming(authorization: unknown, after?: unknown) {
    const start = cursor(after);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const result = await client.query<RideRow & CommunityColumns>(`
        SELECT ${rideColumns("$1")}, ${communityColumns}
        FROM rides r ${memberships}
        WHERE r.state IN ('draft', 'active')
          AND ($2::uuid IS NULL OR (${upcomingOrder("r")}) > (
            SELECT ${upcomingOrder("cursor")} FROM rides cursor
            JOIN community_memberships cm ON cm.community_id = cursor.community_id AND cm.account_id = $1
            WHERE cursor.id = $2))
        ORDER BY ${upcomingOrder("r")} LIMIT ${pageSize + 1}
      `, [account.id, start]);
      const rides: readonly MyRide[] = Object.freeze(result.rows.slice(0, pageSize).map((row) =>
        Object.freeze({ ride: summary(row), community: community(row) })));
      return Object.freeze({ rides, nextCursor: result.rows.length > pageSize ? rides[pageSize - 1].ride.id : null });
    });
  }

  /** Completed rides the rider joined, in the communities they belong to now, the latest finished first. */
  async history(authorization: unknown, after?: unknown) {
    const start = cursor(after);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const result = await client.query<HistoryRow & CommunityColumns>(`
        SELECT ${rideColumns("$1")}, ${historyColumns}, ${communityColumns}
        FROM rides r ${memberships}
        JOIN ride_participants p ON p.ride_id = r.id AND p.account_id = $1
        WHERE r.state = 'completed'
          AND ($2::uuid IS NULL OR (r.ended_at, r.id) < (
            SELECT cursor.ended_at, cursor.id FROM rides cursor
            JOIN ride_participants cp ON cp.ride_id = cursor.id AND cp.account_id = $1
            JOIN community_memberships cm ON cm.community_id = cursor.community_id AND cm.account_id = $1
            WHERE cursor.state = 'completed' AND cursor.id = $2))
        ORDER BY r.ended_at DESC, r.id DESC LIMIT ${pageSize + 1}
      `, [account.id, start]);
      const rides: readonly MyRideHistoryEntry[] = Object.freeze(result.rows.slice(0, pageSize).map((row) =>
        Object.freeze({ ...historyEntry(row), community: community(row) })));
      return Object.freeze({ rides, nextCursor: result.rows.length > pageSize ? rides[pageSize - 1].ride.id : null });
    });
  }

  /** The totals of [history]: every completed ride the rider joined, in the communities they belong to now. */
  statistics(authorization: unknown) {
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const result = await client.query<StatisticsRow>(`
        SELECT ${statisticsColumns}
        FROM rides r ${memberships}
        JOIN ride_participants p ON p.ride_id = r.id AND p.account_id = $1
        WHERE r.state = 'completed'
      `, [account.id]);
      return statisticsOutput(result.rows[0]);
    });
  }
}
