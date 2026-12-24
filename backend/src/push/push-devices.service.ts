import { BadRequestException, Injectable } from "@nestjs/common";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";

export type PushPlatform = "android" | "ios";

/** Most phones one account keeps registered; registering another forgets the one seen longest ago. */
export const devicesPerAccount = 10;

export function pushToken(value: unknown): string {
  if (typeof value !== "string" || value.length < 1 || value.length > 4096 || !/^[A-Za-z0-9:_.-]+$/.test(value)) {
    throw new BadRequestException("Push device token is invalid");
  }
  return value;
}

export function pushPlatform(value: unknown): PushPlatform {
  if (value !== "android" && value !== "ios") throw new BadRequestException("Push device platform is invalid");
  return value;
}

/** The phones where a rider is signed in and asked for notifications (ADR-083). */
@Injectable()
export class PushDevicesService {
  constructor(private readonly accounts: AccountAuthorizationService) {}

  /** Registers this phone's token for the signed-in account, taking it over from any account that had it before. */
  register(authorization: unknown, token: unknown, platform: unknown): Promise<void> {
    const selectedToken = pushToken(token), selectedPlatform = pushPlatform(platform);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      await client.query(`
        INSERT INTO push_devices AS device (token, account_id, platform) VALUES ($1, $2, $3)
        ON CONFLICT (token) DO UPDATE SET account_id = EXCLUDED.account_id, platform = EXCLUDED.platform,
          created_at = CASE WHEN device.account_id = EXCLUDED.account_id THEN device.created_at ELSE clock_timestamp() END,
          last_seen_at = clock_timestamp()
      `, [selectedToken, account.id, selectedPlatform]);
      await client.query(`
        DELETE FROM push_devices WHERE token IN (
          SELECT token FROM push_devices WHERE account_id = $1 ORDER BY last_seen_at DESC, token OFFSET $2
        )
      `, [account.id, devicesPerAccount]);
    });
  }

  /** Forgets this phone's token for the signed-in account. Forgetting a token the account does not have changes nothing. */
  remove(authorization: unknown, token: unknown): Promise<void> {
    const selectedToken = pushToken(token);
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      await client.query("DELETE FROM push_devices WHERE token = $1 AND account_id = $2", [selectedToken, account.id]);
    });
  }
}
