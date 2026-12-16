import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";

import { CommunityAuthorizationService } from "./community-authorization.service";

type CommunityRole = "Leader" | "Co-leader" | "Member";
export type MemberRow = { account_id: string; role: CommunityRole; display_name: string | null; photo_digest: string | null };
export type CommunityMember = Readonly<{ accountId: string; displayName: string | null; role: CommunityRole; photoDigest: string | null }>;

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Leader first, then Co-leaders, then Members. */
export function roleRank(column: string) {
  return `CASE ${column} WHEN 'Leader' THEN 0 WHEN 'Co-leader' THEN 1 ELSE 2 END`;
}

export function memberOutput(row: MemberRow): CommunityMember {
  return Object.freeze({ accountId: row.account_id, displayName: row.display_name, role: row.role, photoDigest: row.photo_digest });
}

/**
 * Who is in a community, for its current members (ADR-073): names and pictures from the riders' own profiles, shown only
 * to people who share the community with them. Members with inactive accounts are left out, as they are from counts.
 */
@Injectable()
export class CommunityMembersService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  list(authorization: unknown, communityId: unknown, after?: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (after !== undefined && (typeof after !== "string" || !uuidPattern.test(after))) {
        throw new BadRequestException("Member selection is invalid");
      }
      // Pages follow role, then account id, so they stay stable while names change.
      const result = await client.query<MemberRow>(`
        SELECT m.account_id, m.role, profile.display_name, photo.digest AS photo_digest
        FROM community_memberships m
        JOIN accounts a ON a.id = m.account_id AND a.state = 'active'
        LEFT JOIN rider_profiles profile ON profile.account_id = m.account_id
        LEFT JOIN rider_profile_photos photo ON photo.account_id = m.account_id
        WHERE m.community_id = $1 AND ($2::uuid IS NULL OR (${roleRank("m.role")}, m.account_id) > (
          SELECT ${roleRank("cursor.role")}, cursor.account_id FROM community_memberships cursor
          WHERE cursor.community_id = $1 AND cursor.account_id = $2))
        ORDER BY ${roleRank("m.role")}, m.account_id LIMIT 51
      `, [context.communityId, after ?? null]);
      const members = Object.freeze(result.rows.slice(0, 50).map(memberOutput));
      return Object.freeze({ members, nextCursor: result.rows.length > 50 ? members[49].accountId : null });
    });
  }

  photo(authorization: unknown, communityId: unknown, accountId: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (typeof accountId !== "string" || !uuidPattern.test(accountId)) throw new BadRequestException("Member selection is invalid");
      const result = await client.query<{ png_bytes: Buffer; digest: string }>(`
        SELECT photo.png_bytes, photo.digest FROM community_memberships m
        JOIN accounts a ON a.id = m.account_id AND a.state = 'active'
        JOIN rider_profile_photos photo ON photo.account_id = m.account_id
        WHERE m.community_id = $1 AND m.account_id = $2
      `, [context.communityId, accountId]);
      if (!result.rows[0]) throw new NotFoundException("Picture is unavailable");
      return result.rows[0];
    });
  }
}
