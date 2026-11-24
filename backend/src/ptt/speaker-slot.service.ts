import { BadRequestException, ConflictException, Injectable } from "@nestjs/common";

import { ActiveRideAuthorizationService } from "../rides/active-ride-authorization.service";

type SlotRow = { speaker_account_id: string; session_id: string; fence: string; claimed_at: Date };
export type SpeakerClaim = Readonly<{ rideId: string; communityId: string; speakerAccountId: string;
  sessionId: string; fence: string; claimedAt: string }>;

function sessionIdentifier(value: unknown): asserts value is string {
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Speaker session id is invalid");
  }
}
function fenceIdentifier(value: unknown): asserts value is string {
  if (typeof value !== "string" || value.length > 19 || !/^[1-9][0-9]*$/.test(value) || BigInt(value) > 9223372036854775807n) {
    throw new BadRequestException("Speaker fence is invalid");
  }
}

@Injectable()
export class SpeakerSlotService {
  constructor(private readonly activeRides: ActiveRideAuthorizationService) {}

  claim(authorization: unknown, communityId: unknown, rideId: unknown, sessionId: unknown): Promise<SpeakerClaim> {
    sessionIdentifier(sessionId);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const row = (await client.query<SlotRow>(`
        INSERT INTO ride_speaker_slots AS slot (ride_id, speaker_account_id, session_id, fence, claimed_at)
        VALUES ($1, $2, $3, 1, clock_timestamp())
        ON CONFLICT (ride_id) DO UPDATE SET
          speaker_account_id = EXCLUDED.speaker_account_id,
          session_id = EXCLUDED.session_id,
          fence = CASE WHEN slot.speaker_account_id IS NULL THEN slot.fence + 1 ELSE slot.fence END,
          claimed_at = COALESCE(slot.claimed_at, EXCLUDED.claimed_at),
          changed_at = CASE WHEN slot.speaker_account_id IS NULL THEN clock_timestamp() ELSE slot.changed_at END
        WHERE slot.speaker_account_id IS NULL OR
          (slot.speaker_account_id = EXCLUDED.speaker_account_id AND slot.session_id = EXCLUDED.session_id)
        RETURNING speaker_account_id, session_id, fence, claimed_at
      `, [context.rideId, context.accountId, sessionId])).rows[0];
      if (!row) throw new ConflictException("Ride speaker is busy");
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        speakerAccountId: row.speaker_account_id, sessionId: row.session_id,
        fence: row.fence, claimedAt: row.claimed_at.toISOString() });
    });
  }

  release(authorization: unknown, communityId: unknown, rideId: unknown, sessionId: unknown, fence: unknown): Promise<Readonly<{ released: boolean }>> {
    sessionIdentifier(sessionId); fenceIdentifier(fence);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const result = await client.query(`
        UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
          fence = fence + 1, changed_at = clock_timestamp()
        WHERE ride_id = $1 AND speaker_account_id = $2 AND session_id = $3 AND fence = $4
      `, [context.rideId, context.accountId, sessionId, fence]);
      return Object.freeze({ released: result.rowCount === 1 });
    });
  }
}
