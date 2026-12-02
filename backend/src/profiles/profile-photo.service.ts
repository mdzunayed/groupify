import { BadRequestException, HttpException, Injectable, NotFoundException } from "@nestjs/common";
import { createHash } from "node:crypto";
import type { IncomingMessage } from "node:http";
import sharp from "sharp";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import { DevelopmentIdentityService } from "../identity/development-identity.service";

type Photo = { png_bytes: Buffer; digest: string };
const maxInputBytes = 3_000_000;

function format(request: IncomingMessage): "image/jpeg" | "image/png" {
  const type = request.headers["content-type"]?.trim().toLowerCase();
  if (type !== "image/jpeg" && type !== "image/png") throw new HttpException("Picture must be JPEG or PNG", 415);
  return type;
}
async function imageBytes(request: IncomingMessage): Promise<Buffer> {
  const size = request.headers["content-length"];
  if (size !== undefined && (!/^\d+$/.test(size) || Number(size) > maxInputBytes)) {
    throw new HttpException("Picture is too large", 413);
  }
  const chunks: Buffer[] = [];
  let total = 0;
  for await (const part of request) {
    const chunk = Buffer.isBuffer(part) ? part : Buffer.from(part);
    total += chunk.length;
    if (total > maxInputBytes) throw new HttpException("Picture is too large", 413);
    chunks.push(chunk);
  }
  if (total < 16) throw new BadRequestException("Picture is invalid");
  return Buffer.concat(chunks, total);
}

@Injectable()
export class ProfilePhotoService {
  constructor(private readonly accounts: AccountAuthorizationService,
    private readonly identity: DevelopmentIdentityService) {}

  async get(authorization: unknown): Promise<Photo> {
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const photo = await client.query<Photo>(
        "SELECT png_bytes, digest FROM rider_profile_photos WHERE account_id = $1", [account.id]);
      if (!photo.rows[0]) throw new NotFoundException("Picture is absent");
      return photo.rows[0];
    });
  }

  async put(authorization: unknown, request: IncomingMessage): Promise<{ digest: string }> {
    await this.identity.verifyBearer(authorization);
    const type = format(request);
    const input = await imageBytes(request);
    const jpeg = input[0] === 0xff && input[1] === 0xd8 && input[2] === 0xff;
    const png = input.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]));
    if (type === "image/jpeg" ? !jpeg : !png) throw new BadRequestException("Picture is invalid");
    let cleaned: Buffer;
    try {
      cleaned = await sharp(input, { limitInputPixels: 4_000_000, failOn: "error" })
        .rotate().resize(512, 512, { fit: "cover" }).png({ compressionLevel: 9 }).toBuffer();
    } catch { throw new BadRequestException("Picture is invalid"); }
    if (cleaned.length > 1_500_000) throw new HttpException("Picture is too large", 413);
    const digest = createHash("sha256").update(cleaned).digest("hex");
    return this.accounts.withActiveAccount(authorization, async (client, account) => {
      const profile = await client.query("SELECT 1 FROM rider_profiles WHERE account_id = $1", [account.id]);
      if (!profile.rowCount) throw new NotFoundException("Profile is absent");
      await client.query(`INSERT INTO rider_profile_photos(account_id, png_bytes, digest)
        VALUES ($1, $2, $3) ON CONFLICT (account_id) DO UPDATE SET
        png_bytes = EXCLUDED.png_bytes, digest = EXCLUDED.digest,
        version = rider_profile_photos.version + 1, updated_at = clock_timestamp()`,
      [account.id, cleaned, digest]);
      return { digest };
    });
  }

  async remove(authorization: unknown): Promise<void> {
    await this.accounts.withActiveAccount(authorization, async (client, account) => {
      await client.query("DELETE FROM rider_profile_photos WHERE account_id = $1", [account.id]);
    });
  }
}
