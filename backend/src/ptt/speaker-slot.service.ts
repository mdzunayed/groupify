import { BadRequestException, ConflictException, Injectable, Optional } from "@nestjs/common";

import { RideSignalsService } from "../realtime/ride-signals.service";
import { ActiveRideAuthorizationService } from "../rides/active-ride-authorization.service";

type SlotRow = { speaker_account_id: string; speaker_role: "Leader" | "Co-leader" | "Member"; session_id: string; fence: string; claimed_at: Date };
export type SpeakerClaim = Readonly<{ rideId: string; communityId: string; speakerAccountId: string;
  speakerRole: SlotRow["speaker_role"]; sessionId: string; fence: string; claimedAt: string }>;
/** Who holds a ride's floor. Only the speaker's own account receives the control session and fence it needs to release. */
export type SpeakerView = Readonly<{ rideId: string; speaker: Readonly<{ accountId: string; role: SlotRow["speaker_role"];
  claimedAt: string; control: Readonly<{ sessionId: string; fence: string }> | null }> | null }>;

export function claimView(claim: SpeakerClaim): SpeakerView {
  return Object.freeze({ rideId: claim.rideId, speaker: Object.freeze({ accountId: claim.speakerAccountId, role: claim.speakerRole,
    claimedAt: claim.claimedAt, control: Object.freeze({ sessionId: claim.sessionId, fence: claim.fence }) }) });
}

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
  constructor(private readonly activeRides: ActiveRideAuthorizationService, @Optional() private readonly signals?: RideSignalsService) {}

  async claim(authorization: unknown, communityId: unknown, rideId: unknown, sessionId: unknown): Promise<SpeakerClaim> {
    sessionIdentifier(sessionId);
    const claim = await this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const row = (await client.query<SlotRow>(`
        INSERT INTO ride_speaker_slots AS slot (ride_id, speaker_account_id, speaker_role, session_id, fence, claimed_at)
        VALUES ($1, $2, $4, $3, 1, clock_timestamp())
        ON CONFLICT (ride_id) DO UPDATE SET
          speaker_account_id = EXCLUDED.speaker_account_id,
          speaker_role = EXCLUDED.speaker_role,
          session_id = EXCLUDED.session_id,
          fence = CASE WHEN slot.speaker_account_id = EXCLUDED.speaker_account_id AND slot.session_id = EXCLUDED.session_id
            THEN slot.fence ELSE slot.fence + 1 END,
          claimed_at = CASE WHEN slot.speaker_account_id = EXCLUDED.speaker_account_id AND slot.session_id = EXCLUDED.session_id
            THEN slot.claimed_at ELSE EXCLUDED.claimed_at END,
          changed_at = CASE WHEN slot.speaker_account_id = EXCLUDED.speaker_account_id AND slot.session_id = EXCLUDED.session_id
            THEN slot.changed_at ELSE clock_timestamp() END
        WHERE slot.speaker_account_id IS NULL OR
          (slot.speaker_account_id = EXCLUDED.speaker_account_id AND slot.session_id = EXCLUDED.session_id) OR
          (slot.speaker_account_id <> EXCLUDED.speaker_account_id AND slot.speaker_role = 'Member' AND
            EXCLUDED.speaker_role IN ('Leader', 'Co-leader'))
        RETURNING speaker_account_id, speaker_role, session_id, fence, claimed_at
      `, [context.rideId, context.accountId, sessionId, context.role])).rows[0];
      if (!row) throw new ConflictException("Ride speaker is busy");
      return Object.freeze({ rideId: context.rideId, communityId: context.communityId,
        speakerAccountId: row.speaker_account_id, speakerRole: row.speaker_role, sessionId: row.session_id,
        fence: row.fence, claimedAt: row.claimed_at.toISOString() });
    });
    this.signals?.emit(claim.rideId, "speaker");
    return claim;
  }

  /** The current holder for a current active participant. Reading never changes the slot or its generation. */
  current(authorization: unknown, communityId: unknown, rideId: unknown): Promise<SpeakerView> {
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const row = (await client.query<SlotRow>(`
        SELECT speaker_account_id, speaker_role, session_id, fence, claimed_at FROM ride_speaker_slots
        WHERE ride_id = $1 AND speaker_account_id IS NOT NULL
      `, [context.rideId])).rows[0];
      const own = row?.speaker_account_id === context.accountId;
      return Object.freeze({ rideId: context.rideId, speaker: row ? Object.freeze({ accountId: row.speaker_account_id,
        role: row.speaker_role, claimedAt: row.claimed_at.toISOString(),
        control: own ? Object.freeze({ sessionId: row.session_id, fence: row.fence }) : null }) : null });
    });
  }

  async release(authorization: unknown, communityId: unknown, rideId: unknown, sessionId: unknown, fence: unknown): Promise<Readonly<{ released: boolean }>> {
    sessionIdentifier(sessionId); fenceIdentifier(fence);
    let releasedRide = undefined as string | undefined;
    const outcome = await this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const result = await client.query(`
        UPDATE ride_speaker_slots SET speaker_account_id = NULL, session_id = NULL, claimed_at = NULL,
          fence = fence + 1, changed_at = clock_timestamp()
        WHERE ride_id = $1 AND speaker_account_id = $2 AND session_id = $3 AND fence = $4
      `, [context.rideId, context.accountId, sessionId, fence]);
      if (result.rowCount === 1) releasedRide = context.rideId;
      return Object.freeze({ released: result.rowCount === 1 });
    });
    if (releasedRide) this.signals?.emit(releasedRide, "speaker");
    return outcome;
  }
}
