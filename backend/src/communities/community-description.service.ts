import { BadRequestException, Injectable } from "@nestjs/common";

import { CommunityAuthorizationService } from "./community-authorization.service";

export const communityDescriptionMaxLength = 300;

/**
 * A community description (ADR-075): NFC, trimmed, Windows line ends made plain, 1-300 code points, and no control
 * characters other than line breaks. An empty text clears it, as does null.
 */
export function communityDescription(value: unknown): string | null {
  if (value === null) return null;
  if (typeof value !== "string") throw new BadRequestException("Community description is invalid");
  const normalized = value.normalize("NFC").replace(/\r\n?/g, "\n").trim();
  if (!normalized) return null;
  if (Array.from(normalized).length > communityDescriptionMaxLength || /[\p{Cs}]|(?!\n)\p{Cc}/u.test(normalized)) {
    throw new BadRequestException("Community description is invalid");
  }
  return normalized;
}

@Injectable()
export class CommunityDescriptionService {
  constructor(private readonly communities: CommunityAuthorizationService) {}

  /** Leaders and Co-leaders replace the description; members read it with their community list. */
  replace(authorization: unknown, communityId: unknown, value: unknown) {
    const description = communityDescription(value);
    return this.communities.withManagementCapability(authorization, communityId, "manage_profile", async (client, context) => {
      const result = await client.query<{ id: string; description: string | null }>(
        "UPDATE communities SET description = $2 WHERE id = $1 AND archived_at IS NULL RETURNING id, description",
        [context.communityId, description]);
      return Object.freeze({ id: result.rows[0].id, description: result.rows[0].description });
    });
  }
}
