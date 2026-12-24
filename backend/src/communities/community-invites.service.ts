import { BadRequestException, HttpException, Injectable, NotFoundException } from "@nestjs/common";
import { randomInt } from "node:crypto";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import { CommunityAuthorizationService } from "./community-authorization.service";

/** A community's live invite code (ADR-079). */
export type CommunityInvite = Readonly<{ code: string; expiresAt: string }>;
type CommunityRole = "Leader" | "Co-leader" | "Member";
export type JoinedCommunity = Readonly<{ id: string; name: string; role: CommunityRole; alreadyMember: boolean }>;

/** 32 characters without 0, O, 1 or I, so a code read aloud or typed from a message is not mistaken. */
export const inviteAlphabet = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
export const inviteCodeLength = 8;
/** How long a code works after it is made. */
export const inviteLifetimeDays = 7;
/** Failed join attempts one account may make in [inviteAttemptWindowMs] before it is asked to wait. */
export const inviteAttemptLimit = 10;
export const inviteAttemptWindowMs = 15 * 60 * 1000;

const codePattern = new RegExp(`^[${inviteAlphabet}]{${inviteCodeLength}}$`);

/** A new random code; `crypto.randomInt` keeps every character equally likely. */
export function newInviteCode(random: (max: number) => number = randomInt): string {
  return Array.from({ length: inviteCodeLength }, () => inviteAlphabet[random(inviteAlphabet.length)]).join("");
}

/**
 * The code a rider typed, as stored: case, spaces and dashes are ignored, so "7k4q-m2xp" finds 7K4QM2XP. Returns null for
 * text that cannot be a code. Anything other than a short string is a malformed request.
 */
export function typedInviteCode(value: unknown): string | null {
  if (typeof value !== "string" || value.length > 32) throw new BadRequestException("Invite code is invalid");
  const code = value.replace(/[\s-]/g, "").toUpperCase();
  return codePattern.test(code) ? code : null;
}

function output(row: { code: string; expires_at: Date }): CommunityInvite {
  return Object.freeze({ code: row.code, expiresAt: row.expires_at.toISOString() });
}

/**
 * Invite codes (ADR-079). Leaders and Co-leaders make, read and turn off their community's code (the approved
 * manage_invitations grant); any active rider who enters a live code joins as a Member at once.
 */
@Injectable()
export class CommunityInvitesService {
  /** Failed join attempts per account in the current window. Kept in this process, like the backend itself today. */
  private readonly failures = new Map<string, { count: number; since: number }>();

  /** The clock for the attempt window; tests replace it. */
  now: () => number = Date.now;

  constructor(private readonly accounts: AccountAuthorizationService, private readonly communities: CommunityAuthorizationService) {}

  /** Makes a new code that works for seven days and turns off the one before it. */
  create(authorization: unknown, communityId: unknown): Promise<CommunityInvite> {
    return this.communities.withManagementCapability(authorization, communityId, "manage_invitations", async (client, context) => {
      // Codes for one community are made one at a time, so two at once cannot both be live.
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [JSON.stringify(["community_invite", context.communityId])]);
      await client.query("UPDATE community_invites SET revoked_at = clock_timestamp() WHERE community_id = $1 AND revoked_at IS NULL",
        [context.communityId]);
      // A clash with an earlier code is very unlikely (one in about 10^12); try another rather than fail.
      for (let attempt = 0; attempt < 5; attempt += 1) {
        const inserted = await client.query<{ code: string; expires_at: Date }>(`
          INSERT INTO community_invites (code, community_id, created_by, expires_at)
          VALUES ($1, $2, $3, clock_timestamp() + make_interval(days => $4))
          ON CONFLICT (code) DO NOTHING RETURNING code, expires_at
        `, [newInviteCode(), context.communityId, context.accountId, inviteLifetimeDays]);
        if (inserted.rows[0]) return output(inserted.rows[0]);
      }
      throw new Error("Invite code space exhausted");
    });
  }

  /** The community's code while it works, or null. */
  current(authorization: unknown, communityId: unknown): Promise<CommunityInvite | null> {
    return this.communities.withManagementCapability(authorization, communityId, "manage_invitations", async (client, context) => {
      const result = await client.query<{ code: string; expires_at: Date }>(`
        SELECT code, expires_at FROM community_invites
        WHERE community_id = $1 AND revoked_at IS NULL AND expires_at > clock_timestamp()
      `, [context.communityId]);
      return result.rows[0] ? output(result.rows[0]) : null;
    });
  }

  /** Turns the code off; riders who already joined stay members. */
  revoke(authorization: unknown, communityId: unknown): Promise<void> {
    return this.communities.withManagementCapability(authorization, communityId, "manage_invitations", async (client, context) => {
      await client.query("UPDATE community_invites SET revoked_at = clock_timestamp() WHERE community_id = $1 AND revoked_at IS NULL",
        [context.communityId]);
    });
  }

  /**
   * Joins the community whose live code this is, as a Member. A rider who is already in it gets it back unchanged. An
   * unknown, expired or turned-off code, or one whose community is closed, all give the same answer.
   */
  async join(authorization: unknown, value: unknown): Promise<JoinedCommunity> {
    const code = typedInviteCode(value);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      this.refuseWhileLimited(account.id);
      const found = code === null ? undefined : (await client.query<{ community_id: string; name: string }>(`
        SELECT i.community_id, c.name FROM community_invites i JOIN communities c ON c.id = i.community_id
        WHERE i.code = $1 AND i.revoked_at IS NULL AND i.expires_at > clock_timestamp() AND c.archived_at IS NULL
        FOR SHARE OF i, c
      `, [code])).rows[0];
      if (!found) {
        this.recordFailure(account.id);
        throw new NotFoundException("Invite code is not valid");
      }
      const inserted = await client.query<{ role: CommunityRole }>(`
        INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')
        ON CONFLICT (community_id, account_id) DO NOTHING RETURNING role
      `, [found.community_id, account.id]);
      if (inserted.rows[0]) {
        return Object.freeze({ id: found.community_id, name: found.name, role: inserted.rows[0].role, alreadyMember: false });
      }
      const existing = await client.query<{ role: CommunityRole }>(
        "SELECT role FROM community_memberships WHERE community_id = $1 AND account_id = $2 FOR SHARE", [found.community_id, account.id]);
      return Object.freeze({ id: found.community_id, name: found.name, role: existing.rows[0].role, alreadyMember: true });
    });
  }

  private refuseWhileLimited(accountId: string) {
    const entry = this.failures.get(accountId);
    if (!entry) return;
    if (this.now() - entry.since >= inviteAttemptWindowMs) {
      this.failures.delete(accountId);
      return;
    }
    if (entry.count >= inviteAttemptLimit) throw new HttpException("Too many invite code attempts", 429);
  }

  private recordFailure(accountId: string) {
    const now = this.now();
    const entry = this.failures.get(accountId);
    if (!entry || now - entry.since >= inviteAttemptWindowMs) this.failures.set(accountId, { count: 1, since: now });
    else entry.count += 1;
    // Old entries leave as accounts try again; this bounds the map if many accounts fail once and never return.
    if (this.failures.size > 10_000) {
      for (const [key, value] of this.failures) if (now - value.since >= inviteAttemptWindowMs) this.failures.delete(key);
    }
  }
}
