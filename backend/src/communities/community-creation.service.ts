import { BadRequestException, ConflictException, Injectable } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";

export type CreatedCommunity = Readonly<{ id: string; name: string; role: "Leader" }>;

@Injectable()
export class CommunityCreationService {
  constructor(private readonly accounts: AccountAuthorizationService) {}

  async create(authorization: unknown, name: unknown, requestKey?: unknown): Promise<CreatedCommunity> {
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      if (typeof name !== "string") throw new BadRequestException("Community name is invalid");
      const normalized = name.normalize("NFC").trim();
      if (!normalized || Array.from(normalized).length > 100 || /[\p{Cc}\p{Cs}]/u.test(normalized)) {
        throw new BadRequestException("Community name is invalid");
      }
      let key: string | undefined;
      if (requestKey !== undefined) {
        if (typeof requestKey !== "string" || requestKey.length !== 36 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(requestKey)) {
          throw new BadRequestException("Community request key is invalid");
        }
        key = requestKey.toLowerCase();
        await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [JSON.stringify(["community", account.id, key])]);
        const previous = await client.query<{ community_id: string; name: string }>(
          "SELECT community_id, name FROM community_creation_requests WHERE account_id = $1 AND request_key = $2", [account.id, key]);
        const receipt = previous.rows[0];
        if (receipt) {
          if (receipt.name !== normalized) throw new ConflictException("Community request key has a different intention");
          return Object.freeze({ id: receipt.community_id, name: receipt.name, role: "Leader" as const });
        }
      }
      const result = await client.query<{ id: string; name: string }>(
        "INSERT INTO communities (name, created_by) VALUES ($1, $2) RETURNING id, name", [normalized, account.id],
      );
      const community = result.rows[0];
      await client.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Leader')",
        [community.id, account.id]);
      if (key) {
        await client.query("INSERT INTO community_creation_requests (account_id, request_key, name, community_id) VALUES ($1, $2, $3, $4)",
          [account.id, key, normalized, community.id]);
      }
      return Object.freeze({ id: community.id, name: community.name, role: "Leader" });
    });
  }
}
