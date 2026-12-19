import { BadRequestException, Injectable, NotFoundException } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import { CommunityAuthorizationService } from "./community-authorization.service";

export type CommunityVisibility = "private" | "public";
export type DiscoveredCommunity = Readonly<{ id: string; name: string; description: string | null; memberCount: number }>;
export type JoinedCommunity = Readonly<{ id: string; name: string; role: "Leader" | "Co-leader" | "Member"; memberCount: number;
  description: string | null; visibility: CommunityVisibility }>;

export const discoverPageSize = 50;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** A Discover search (ADR-083): NFC and trimmed, at most 100 code points (a community name's limit), one line. Empty is no search. */
export function discoverSearch(value: unknown): string | null {
  if (value === undefined) return null;
  if (typeof value !== "string") throw new BadRequestException("Community search is invalid");
  const normalized = value.normalize("NFC").trim();
  if (!normalized) return null;
  if (Array.from(normalized).length > 100 || /[\p{Cc}\p{Cs}]/u.test(normalized)) throw new BadRequestException("Community search is invalid");
  return normalized;
}

export function communityVisibility(value: unknown): CommunityVisibility {
  if (value !== "private" && value !== "public") throw new BadRequestException("Community visibility is invalid");
  return value;
}

// memberCount counts the members whose accounts are active, as the rider's own community list does.
const memberCount = `(SELECT COUNT(*) FROM community_memberships counted
  JOIN accounts a ON a.id = counted.account_id AND a.state = 'active' WHERE counted.community_id = c.id)::int`;

/**
 * Public communities (ADR-083). A Leader makes a community public or private again. Any active rider lists the public
 * communities they are not in and joins one as a Member. A private community is never listed, and joining one fails
 * exactly as joining a community that does not exist does.
 */
@Injectable()
export class CommunityDiscoveryService {
  constructor(private readonly accounts: AccountAuthorizationService, private readonly communities: CommunityAuthorizationService) {}

  async discover(authorization: unknown, search: unknown, after?: unknown) {
    const text = discoverSearch(search);
    if (after !== undefined && (typeof after !== "string" || !uuid.test(after))) throw new BadRequestException("Community selection is invalid");
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      // The search matches anywhere in the name, ignoring case; % _ and \ in it are matched as themselves.
      const pattern = text === null ? null : `%${text.replace(/[\\%_]/g, (character) => `\\${character}`)}%`;
      const result = await client.query<{ id: string; name: string; description: string | null; member_count: number }>(`
        SELECT c.id, c.name, c.description, ${memberCount} AS member_count
        FROM communities c
        WHERE c.visibility = 'public' AND c.archived_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM community_memberships mine WHERE mine.community_id = c.id AND mine.account_id = $1)
          AND ($2::text IS NULL OR c.name ILIKE $2 ESCAPE '\\')
          AND ($3::uuid IS NULL OR c.id < $3)
        ORDER BY c.id DESC LIMIT ${discoverPageSize + 1}
      `, [account.id, pattern, after?.toLowerCase() ?? null]);
      const communities = Object.freeze(result.rows.slice(0, discoverPageSize).map((row) =>
        Object.freeze({ id: row.id, name: row.name, description: row.description, memberCount: row.member_count })));
      return Object.freeze({ communities, nextCursor: result.rows.length > discoverPageSize ? communities[discoverPageSize - 1].id : null });
    });
  }

  /** Joins a public community as a Member. A rider who is already a member keeps their role and nothing changes. */
  async join(authorization: unknown, communityId: unknown): Promise<JoinedCommunity> {
    if (typeof communityId !== "string" || !uuid.test(communityId)) throw new BadRequestException("Community id is invalid");
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      // The share lock holds visibility and archiving steady until the membership is written.
      const found = await client.query<{ id: string; visibility: CommunityVisibility }>(
        "SELECT id, visibility FROM communities WHERE id = $1 AND archived_at IS NULL FOR SHARE", [communityId]);
      const community = found.rows[0];
      if (!community) throw new NotFoundException("Community is not open to join");
      if (community.visibility === "public") {
        await client.query(`INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')
          ON CONFLICT (community_id, account_id) DO NOTHING`, [community.id, account.id]);
      }
      const result = await client.query<{ id: string; name: string; description: string | null; visibility: CommunityVisibility;
        role: JoinedCommunity["role"]; member_count: number }>(`
        SELECT c.id, c.name, c.description, c.visibility, m.role, ${memberCount} AS member_count
        FROM communities c JOIN community_memberships m ON m.community_id = c.id AND m.account_id = $2
        WHERE c.id = $1 FOR SHARE OF m
      `, [community.id, account.id]);
      const row = result.rows[0];
      // Not a member and not public: the same answer as a community that does not exist, so private ones stay unseen.
      if (!row) throw new NotFoundException("Community is not open to join");
      return Object.freeze({ id: row.id, name: row.name, role: row.role, memberCount: row.member_count, description: row.description,
        visibility: row.visibility });
    });
  }

  /** Leaders choose who may join (manage_membership), so only a Leader changes visibility. */
  async setVisibility(authorization: unknown, communityId: unknown, value: unknown) {
    const visibility = communityVisibility(value);
    return this.communities.withManagementCapability(authorization, communityId, "manage_membership", async (client, context) => {
      const result = await client.query<{ id: string; visibility: CommunityVisibility }>(
        "UPDATE communities SET visibility = $2 WHERE id = $1 AND archived_at IS NULL RETURNING id, visibility",
        [context.communityId, visibility]);
      return Object.freeze({ id: result.rows[0].id, visibility: result.rows[0].visibility });
    });
  }
}
