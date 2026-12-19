import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from "@nestjs/common";
import { createHash, randomBytes } from "node:crypto";
import type { Client } from "pg";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import { CommunityAuthorizationService } from "./community-authorization.service";
import type { CommunityVisibility, JoinedCommunity } from "./community-discovery.service";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** How long an invite code works (OD-14, approved 2026-12-19). */
export const invitationDays = 7;

// Crockford's base32: no I, L, O or U, so a code read aloud or retyped is not misread.
const alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/** A new invite code: 80 random bits as 16 characters in groups of four, such as "7KQ2-M9XD-4TRB-H3WP". */
export function newInvitationCode(bytes: Buffer = randomBytes(10)): string {
  let bits = 0, value = 0, code = "";
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      code += alphabet[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  return code.match(/.{4}/g)!.join("-");
}

/**
 * An invite code as a rider may type or paste it: any case, with spaces or dashes, and O, I or L for 0, 1 and 1, as
 * Crockford's base32 reads them. Anything else is a 400, so it never reaches the database.
 */
export function invitationCode(value: unknown): string {
  if (typeof value !== "string" || value.length > 64) throw new BadRequestException("Invite code is invalid");
  const code = value.toUpperCase().replace(/[\s-]/g, "").replace(/O/g, "0").replace(/[IL]/g, "1");
  if (code.length !== 16 || [...code].some((character) => !alphabet.includes(character))) {
    throw new BadRequestException("Invite code is invalid");
  }
  return code;
}

function digest(code: string) {
  return createHash("sha256").update(code, "utf8").digest();
}

export type CommunityInvitation = Readonly<{ code: string; expiresAt: Date }>;
export type InvitedCommunity = Readonly<{ communityId: string; name: string; description: string | null; memberCount: number;
  expiresAt: Date; joined: boolean }>;

const memberCount = `(SELECT COUNT(*) FROM community_memberships counted
  JOIN accounts a ON a.id = counted.account_id AND a.state = 'active' WHERE counted.community_id = c.id)::int`;

// A code works until it expires, while its community is not archived and its maker is still a Leader or Co-leader there.
const working = `i.expires_at > clock_timestamp() AND c.archived_at IS NULL AND EXISTS (
  SELECT 1 FROM community_memberships maker JOIN accounts ma ON ma.id = maker.account_id AND ma.state = 'active'
  WHERE maker.community_id = i.community_id AND maker.account_id = i.created_by AND maker.role IN ('Leader', 'Co-leader'))`;

/**
 * Leaving a community, removing a member, and invite codes (ADR-085, OD-14 approved 2026-12-19).
 *
 * Any member but a Leader may leave; a Leader cannot yet, because handing over leadership is not built. A Leader removes
 * a Co-leader or a Member, and a Co-leader removes a Member. Leaving and removal both take the rider off the community's
 * rides at once: off an active ride, out of "going" for planned ones, and, through the membership triggers, out of
 * location sharing and the talk turn. A rider whose SOS is still open stays until it is resolved.
 *
 * A Leader or Co-leader makes an invite code; any active rider who has it joins as a Member, public community or
 * private, until it expires 7 days later, the community is archived, or its maker is no longer a Leader or Co-leader.
 */
@Injectable()
export class CommunityMembershipChangesService {
  constructor(private readonly accounts: AccountAuthorizationService, private readonly communities: CommunityAuthorizationService) {}

  leave(authorization: unknown, communityId: unknown): Promise<void> {
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (context.role === "Leader") throw new ConflictException("A Leader cannot leave the community");
      await this.takeOff(client, context.communityId, context.accountId, "Your SOS must be resolved before you leave");
    });
  }

  async remove(authorization: unknown, communityId: unknown, accountId: unknown): Promise<void> {
    if (typeof accountId !== "string" || !uuid.test(accountId)) throw new BadRequestException("Account id is invalid");
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (accountId.toLowerCase() === context.accountId) throw new BadRequestException("Leave the community instead of removing yourself");
      if (context.role === "Member") throw new ForbiddenException("Community access is not allowed");
      const found = await client.query<{ role: "Leader" | "Co-leader" | "Member" }>(
        "SELECT role FROM community_memberships WHERE community_id = $1 AND account_id = $2 FOR UPDATE",
        [context.communityId, accountId.toLowerCase()]);
      const target = found.rows[0];
      if (!target) throw new NotFoundException("Member is not in this community");
      const allowed = context.role === "Leader" ? target.role !== "Leader" : target.role === "Member";
      if (!allowed) throw new ForbiddenException("Community access is not allowed");
      await this.takeOff(client, context.communityId, accountId.toLowerCase(), "This member's SOS must be resolved first");
    });
  }

  private async takeOff(client: Client, communityId: string, accountId: string, sosMessage: string) {
    await client.query("SELECT 1 FROM community_memberships WHERE community_id = $1 AND account_id = $2 FOR UPDATE", [communityId, accountId]);
    const open = await client.query(`SELECT 1 FROM ride_emergencies e JOIN rides r ON r.id = e.ride_id
      WHERE r.community_id = $1 AND e.triggered_by = $2 AND e.resolved_at IS NULL LIMIT 1`, [communityId, accountId]);
    if (open.rowCount) throw new ConflictException(sosMessage);
    await client.query(`UPDATE ride_participants p SET left_at = GREATEST(clock_timestamp(), p.joined_at)
      FROM rides r WHERE r.id = p.ride_id AND r.community_id = $1 AND p.account_id = $2 AND p.left_at IS NULL`, [communityId, accountId]);
    await client.query(`DELETE FROM ride_going g USING rides r WHERE r.id = g.ride_id AND r.community_id = $1 AND g.account_id = $2`,
      [communityId, accountId]);
    await client.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [communityId, accountId]);
  }

  invite(authorization: unknown, communityId: unknown): Promise<CommunityInvitation> {
    return this.communities.withManagementCapability(authorization, communityId, "manage_invitations", async (client, context) => {
      const code = newInvitationCode();
      const result = await client.query<{ expires_at: Date }>(`INSERT INTO community_invitations (code_digest, community_id, created_by, created_at, expires_at)
        SELECT $1, $2, $3, now, now + make_interval(days => ${invitationDays}) FROM (SELECT clock_timestamp() AS now) instant
        RETURNING expires_at`, [digest(invitationCode(code)), context.communityId, context.accountId]);
      return Object.freeze({ code, expiresAt: result.rows[0].expires_at });
    });
  }

  /** What an invite code is for, so the rider can see the community before joining. */
  async preview(authorization: unknown, code: unknown): Promise<InvitedCommunity> {
    const normalized = invitationCode(code);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const result = await client.query<{ id: string; name: string; description: string | null; member_count: number; expires_at: Date;
        joined: boolean }>(`
        SELECT c.id, c.name, c.description, ${memberCount} AS member_count, i.expires_at,
          EXISTS (SELECT 1 FROM community_memberships mine WHERE mine.community_id = c.id AND mine.account_id = $2) AS joined
        FROM community_invitations i JOIN communities c ON c.id = i.community_id
        WHERE i.code_digest = $1 AND ${working}
      `, [digest(normalized), account.id]);
      const row = result.rows[0];
      if (!row) throw new NotFoundException("Invite code is not valid or has expired");
      return Object.freeze({ communityId: row.id, name: row.name, description: row.description, memberCount: row.member_count,
        expiresAt: row.expires_at, joined: row.joined });
    });
  }

  /** Joins the community an invite code is for as a Member. A rider already in it keeps their role. */
  async accept(authorization: unknown, code: unknown): Promise<JoinedCommunity> {
    const normalized = invitationCode(code);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      // The share lock holds the community's archiving steady until the membership is written.
      const found = await client.query<{ id: string }>(`
        SELECT c.id FROM community_invitations i JOIN communities c ON c.id = i.community_id
        WHERE i.code_digest = $1 AND ${working} FOR SHARE OF c
      `, [digest(normalized)]);
      const community = found.rows[0];
      if (!community) throw new NotFoundException("Invite code is not valid or has expired");
      await client.query(`INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')
        ON CONFLICT (community_id, account_id) DO NOTHING`, [community.id, account.id]);
      const result = await client.query<{ id: string; name: string; description: string | null; visibility: CommunityVisibility;
        role: JoinedCommunity["role"]; member_count: number }>(`
        SELECT c.id, c.name, c.description, c.visibility, m.role, ${memberCount} AS member_count
        FROM communities c JOIN community_memberships m ON m.community_id = c.id AND m.account_id = $2
        WHERE c.id = $1
      `, [community.id, account.id]);
      const row = result.rows[0];
      return Object.freeze({ id: row.id, name: row.name, role: row.role, memberCount: row.member_count, description: row.description,
        visibility: row.visibility });
    });
  }
}
