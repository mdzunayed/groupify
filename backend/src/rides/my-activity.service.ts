import { BadRequestException, Injectable } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import type { RideCommunity } from "./my-rides.service";

type CommunityRole = RideCommunity["role"];
export type ActivityKind = "ride_created" | "ride_started" | "ride_ended" | "announcement";
type ActivityRow = { id: string; kind: ActivityKind; occurred_at: Date; community_id: string; community_name: string;
  community_role: CommunityRole; ride_id: string | null; ride_title: string | null; announcement_id: string | null;
  announcement_title: string | null; mine: boolean };

/**
 * One line of the rider's community activity (ADR-082): a ride planned, started or ended, or an announcement posted, in
 * one of their communities. `id` is stable and is the page cursor. `mine` is true when the caller did it: planned, started
 * or ended the ride, or posted the announcement.
 */
export type ActivityItem = Readonly<{ id: string; kind: ActivityKind; occurredAt: string; community: RideCommunity;
  ride: Readonly<{ id: string; title: string | null }> | null; announcement: Readonly<{ id: string; title: string }> | null;
  mine: boolean }>;

/** Activity items per page, newest first. */
export const activityPageSize = 20;

const uuid = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
const cursorPattern = new RegExp(`^(ride-(created|started|ended)|announcement)-${uuid}$`, "i");

function cursor(value: unknown): string | null {
  if (value === undefined) return null;
  if (typeof value !== "string" || !cursorPattern.test(value)) throw new BadRequestException("Activity selection is invalid");
  return value.toLowerCase();
}

function output(row: ActivityRow): ActivityItem {
  return Object.freeze({ id: row.id, kind: row.kind, occurredAt: row.occurred_at.toISOString(),
    community: Object.freeze({ id: row.community_id, name: row.community_name, role: row.community_role }),
    ride: row.ride_id === null ? null : Object.freeze({ id: row.ride_id, title: row.ride_title }),
    announcement: row.announcement_id === null ? null : Object.freeze({ id: row.announcement_id, title: row.announcement_title! }),
    mine: row.mine });
}

/**
 * The rider's community activity across all their communities (ADR-082), for Home's Community Activity and the bell. It
 * shows nothing a member cannot already read in each community: the ride lifecycle events of its ride events feed, the
 * ride titles of its ride list, and the titles of its announcements (ADR-081). An archived community, or one the rider has
 * left, adds nothing. It is one statement, so it sees one moment; it needs only an active account.
 */
@Injectable()
export class MyActivityService {
  constructor(private readonly accounts: AccountAuthorizationService) {}

  /** One page of activity, newest first; ties are ordered by id so paging neither repeats nor skips an item. */
  async list(authorization: unknown, after?: unknown) {
    const start = cursor(after);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const result = await client.query<ActivityRow>(`
        WITH mine AS (
          SELECT c.id, c.name, m.role FROM community_memberships m
          JOIN communities c ON c.id = m.community_id AND c.archived_at IS NULL
          WHERE m.account_id = $1
        ), feed AS (
          SELECT ('ride-' || e.kind || '-' || e.ride_id::text) COLLATE "C" AS id, ('ride_' || e.kind) AS kind, e.occurred_at,
            e.community_id, e.ride_id, NULL::uuid AS announcement_id
          FROM ride_lifecycle_events e WHERE e.community_id IN (SELECT id FROM mine)
          UNION ALL
          SELECT ('announcement-' || a.id::text) COLLATE "C", 'announcement', a.created_at, a.community_id, NULL::uuid, a.id
          FROM community_announcements a WHERE a.community_id IN (SELECT id FROM mine)
        )
        SELECT f.id, f.kind, f.occurred_at, mine.id AS community_id, mine.name AS community_name, mine.role AS community_role,
          r.id AS ride_id, r.title AS ride_title, a.id AS announcement_id, a.title AS announcement_title,
          COALESCE(CASE f.kind WHEN 'ride_created' THEN r.created_by = $1 WHEN 'ride_started' THEN r.started_by = $1
            WHEN 'ride_ended' THEN r.ended_by = $1 ELSE a.author_account_id = $1 END, false) AS mine
        FROM feed f
        JOIN mine ON mine.id = f.community_id
        LEFT JOIN rides r ON r.id = f.ride_id
        LEFT JOIN community_announcements a ON a.id = f.announcement_id
        WHERE $2::text IS NULL OR (f.occurred_at, f.id) < (SELECT cursor.occurred_at, cursor.id FROM feed cursor WHERE cursor.id = $2)
        ORDER BY f.occurred_at DESC, f.id DESC LIMIT $3
      `, [account.id, start, activityPageSize + 1]);
      const activity: readonly ActivityItem[] = Object.freeze(result.rows.slice(0, activityPageSize).map(output));
      // An unknown cursor, or one from a community the rider has since left, matches nothing and returns an empty page.
      return Object.freeze({ activity, nextCursor: result.rows.length > activityPageSize ? activity[activityPageSize - 1].id : null });
    });
  }
}
