import { BadRequestException, Injectable } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";

@Injectable()
export class CommunityQueryService {
  constructor(private readonly accounts: AccountAuthorizationService) {}

  listMine(authorization: unknown, after?: unknown) {
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      if (after !== undefined && (typeof after !== "string" || after.length !== 36 ||
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(after))) {
        throw new BadRequestException("Community selection is invalid");
      }
      const result = await client.query<{ id: string; name: string; role: "Leader" | "Co-leader" | "Member" }>(`
        SELECT c.id, c.name, m.role FROM communities c JOIN community_memberships m ON m.community_id = c.id
        WHERE m.account_id = $1 AND c.archived_at IS NULL AND ($2::uuid IS NULL OR c.id < $2) ORDER BY c.id DESC LIMIT 51 FOR SHARE OF m
      `, [account.id, after ?? null]);
      const communities = Object.freeze(result.rows.slice(0, 50).map((row) => Object.freeze({ id: row.id, name: row.name, role: row.role })));
      return Object.freeze({ communities, nextCursor: result.rows.length > 50 ? communities[49].id : null });
    });
  }
}
