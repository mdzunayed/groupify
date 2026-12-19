import { BadRequestException, ConflictException, Injectable } from "@nestjs/common";

import { CommunityAuthorizationService } from "./community-authorization.service";

type CommunityRole = "Leader" | "Co-leader" | "Member";
type AnnouncementRow = { id: string; title: string; body: string; created_at: Date; author_account_id: string;
  author_role: CommunityRole | null; author_name: string | null };

/**
 * A community announcement (ADR-081). The author's name and role are shown while they are still a member with an active
 * account; otherwise both are null and the app says "Former member".
 */
export type CommunityAnnouncement = Readonly<{ id: string; title: string; body: string; createdAt: string;
  author: Readonly<{ accountId: string; displayName: string | null; role: CommunityRole | null }> }>;

export const announcementTitleMaxLength = 80;
export const announcementBodyMaxLength = 1000;
/** Announcements per page, newest first. */
export const announcementPageSize = 20;

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function invalid(): never { throw new BadRequestException("Announcement is invalid"); }

/** The title: NFC, trimmed, 1-80 code points and one line without control characters, like a ride title. */
export function announcementTitle(value: unknown): string {
  if (typeof value !== "string") return invalid();
  const normalized = value.normalize("NFC").trim();
  if (!normalized || Array.from(normalized).length > announcementTitleMaxLength || /[\p{Cc}\p{Cs}]/u.test(normalized)) return invalid();
  return normalized;
}

/** The body: NFC, Windows line ends made plain, trimmed, 1-1000 code points and no control characters but line breaks. */
export function announcementBody(value: unknown): string {
  if (typeof value !== "string") return invalid();
  const normalized = value.normalize("NFC").replace(/\r\n?/g, "\n").trim();
  if (!normalized || Array.from(normalized).length > announcementBodyMaxLength || /[\p{Cs}]|(?!\n)\p{Cc}/u.test(normalized)) return invalid();
  return normalized;
}

function input(body: unknown) {
  if (!body || typeof body !== "object" || Array.isArray(body) || Object.keys(body).sort().join(",") !== "body,requestKey,title") return invalid();
  const value = body as Record<string, unknown>;
  if (typeof value.requestKey !== "string" || !uuidPattern.test(value.requestKey)) return invalid();
  return { requestKey: value.requestKey.toLowerCase(), title: announcementTitle(value.title), body: announcementBody(value.body) };
}

function output(row: AnnouncementRow): CommunityAnnouncement {
  return Object.freeze({ id: row.id, title: row.title, body: row.body, createdAt: row.created_at.toISOString(),
    author: Object.freeze({ accountId: row.author_account_id, displayName: row.author_role === null ? null : row.author_name, role: row.author_role }) });
}

// The author is named only while they are a current member with an active account, as on the member list (ADR-073).
const selectAnnouncement = `
  SELECT a.id, a.title, a.body, a.created_at, a.author_account_id, author.role AS author_role, profile.display_name AS author_name
  FROM community_announcements a
  LEFT JOIN (community_memberships author JOIN accounts account ON account.id = author.account_id AND account.state = 'active')
    ON author.community_id = a.community_id AND author.account_id = a.author_account_id
  LEFT JOIN rider_profiles profile ON profile.account_id = a.author_account_id`;

@Injectable()
export class CommunityAnnouncementsService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  /** One page of the community's announcements, newest first, for any current member. */
  list(authorization: unknown, communityId: unknown, after?: unknown) {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (after !== undefined && (typeof after !== "string" || !uuidPattern.test(after))) throw new BadRequestException("Announcement selection is invalid");
      // An unknown cursor, or one from another community, matches nothing and returns an empty page.
      const result = await client.query<AnnouncementRow>(`${selectAnnouncement}
        WHERE a.community_id = $1 AND ($2::uuid IS NULL OR (a.created_at, a.id) < (
          SELECT cursor.created_at, cursor.id FROM community_announcements cursor WHERE cursor.community_id = $1 AND cursor.id = $2))
        ORDER BY a.created_at DESC, a.id DESC LIMIT $3
      `, [context.communityId, after ?? null, announcementPageSize + 1]);
      const announcements = Object.freeze(result.rows.slice(0, announcementPageSize).map(output));
      return Object.freeze({ announcements,
        nextCursor: result.rows.length > announcementPageSize ? announcements[announcementPageSize - 1].id : null });
    });
  }

  /**
   * A Leader or Co-leader posts an announcement. Posting again with the same request key and text returns the first
   * announcement; the same key with different text is a conflict.
   */
  async post(authorization: unknown, communityId: unknown, body: unknown): Promise<CommunityAnnouncement> {
    const value = input(body);
    return this.communities.withManagementCapability(authorization, communityId, "manage_announcements", async (client, context) => {
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [JSON.stringify(["community_announcements", context.communityId, context.accountId, value.requestKey])]);
      const prior = (await client.query<AnnouncementRow>(`${selectAnnouncement}
        WHERE a.community_id = $1 AND a.author_account_id = $2 AND a.request_key = $3`,
      [context.communityId, context.accountId, value.requestKey])).rows[0];
      if (prior) {
        if (prior.title !== value.title || prior.body !== value.body) throw new ConflictException("Announcement request key has different content");
        return output(prior);
      }
      const id = (await client.query<{ id: string }>(`INSERT INTO community_announcements (community_id, author_account_id, request_key, title, body)
        VALUES ($1, $2, $3, $4, $5) RETURNING id`, [context.communityId, context.accountId, value.requestKey, value.title, value.body])).rows[0].id;
      return output((await client.query<AnnouncementRow>(`${selectAnnouncement} WHERE a.id = $1`, [id])).rows[0]);
    });
  }
}
