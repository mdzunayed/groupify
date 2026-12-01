import { BadRequestException, Injectable } from "@nestjs/common";

import { CommunityAuthorizationService } from "../communities/community-authorization.service";

type Row = { sequence: string; ride_id: string; kind: "created" | "started" | "ended"; occurred_at: Date };
const maximum = BigInt("9223372036854775807");

@Injectable()
export class RideEventsService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  list(authorization: unknown, communityId: unknown, after?: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (after !== undefined && (typeof after !== "string" || !/^(0|[1-9][0-9]*)$/.test(after) || BigInt(after) > maximum)) {
        throw new BadRequestException("Event cursor is invalid");
      }
      // Without a cursor, subscribe at the latest committed event. A client obtains
      // this baseline before loading the ride list so no subsequent change is lost.
      if (after === undefined) {
        const head = await client.query<{ last_sequence: string }>("SELECT last_sequence FROM ride_event_cursors WHERE community_id = $1", [context.communityId]);
        return Object.freeze({ events: Object.freeze([]), nextCursor: head.rows[0]?.last_sequence ?? "0", hasMore: false });
      }
      const result = await client.query<Row>(`
        SELECT sequence, ride_id, kind, occurred_at FROM ride_lifecycle_events
        WHERE community_id = $1 AND sequence > $2::bigint ORDER BY sequence ASC LIMIT 51
      `, [context.communityId, after]);
      const events = Object.freeze(result.rows.slice(0, 50).map((row) => Object.freeze({ sequence: row.sequence, rideId: row.ride_id,
        kind: row.kind, occurredAt: row.occurred_at.toISOString() })));
      return Object.freeze({ events, nextCursor: events.at(-1)?.sequence ?? after, hasMore: result.rows.length > 50 });
    });
  }
}
