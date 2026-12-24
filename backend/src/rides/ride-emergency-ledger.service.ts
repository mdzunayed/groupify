import { BadRequestException, ForbiddenException, Injectable, NotFoundException, Optional, ServiceUnavailableException } from "@nestjs/common";

import { CommunityAuthorizationService } from "../communities/community-authorization.service";
import { PushNotifierService } from "../push/push-notifier.service";
import { RideSignalsService } from "../realtime/ride-signals.service";
import { ActiveRideAuthorizationService, type AuthorizedActiveRide } from "./active-ride-authorization.service";

type EmergencyRow = { id: string; ride_id: string; triggered_by: string; request_key: string;
  triggered_at: Date; resolved_by: string | null; resolved_at: Date | null; location_sample_id: string | null;
  viewer_relation?: "trigger" | "recipient" | "other" };
type LocationRow = { emergency_id: string; latitude: string; longitude: string; accuracy_m: string; captured_at: Date };
export type RideEmergencyRecord = Readonly<{ id: string; rideId: string; triggeredBy: string; triggeredAt: string;
  state: "active" | "resolved"; resolvedBy: string | null; resolvedAt: string | null }>;
export type ActiveEmergencyStatus = RideEmergencyRecord & Readonly<{ viewerRelation: "trigger" | "recipient" | "other";
  location: Readonly<{ latitude: number; longitude: number; accuracyM: number; capturedAt: string }> | null }>;

function identifier(value: unknown): string {
  if (typeof value !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)) {
    throw new BadRequestException("Emergency identifier is invalid");
  }
  return value.toLowerCase();
}
function output(row: EmergencyRow): RideEmergencyRecord {
  return Object.freeze({ id: row.id, rideId: row.ride_id, triggeredBy: row.triggered_by,
    triggeredAt: row.triggered_at.toISOString(), state: row.resolved_at ? "resolved" : "active",
    resolvedBy: row.resolved_by, resolvedAt: row.resolved_at?.toISOString() ?? null });
}

/** Durable SOS state. A committed activation does not prove alert delivery. */
@Injectable()
export class RideEmergencyLedgerService {
  constructor(private readonly activeRides: ActiveRideAuthorizationService,
    private readonly communities: CommunityAuthorizationService, @Optional() private readonly signals?: RideSignalsService,
    @Optional() private readonly push?: PushNotifierService) {}

  async activate(authorization: unknown, communityId: unknown, rideId: unknown, requestKey: unknown): Promise<RideEmergencyRecord> {
    const selectedKey = identifier(requestKey);
    let fresh = undefined as AuthorizedActiveRide | undefined;
    const record = await this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))",
        [JSON.stringify(["sos", context.rideId, context.accountId, selectedKey])]);
      const prior = (await client.query<EmergencyRow>(`
        SELECT * FROM ride_emergencies WHERE ride_id = $1 AND triggered_by = $2 AND request_key = $3
      `, [context.rideId, context.accountId, selectedKey])).rows[0];
      if (prior) return output(prior);
      const latest = (await client.query<{ sample_id: string }>(`
        SELECT sample.sample_id FROM ride_location_samples AS sample
        JOIN ride_location_consents AS consent ON consent.ride_id = sample.ride_id
          AND consent.account_id = sample.account_id
        JOIN ride_participants AS participant ON participant.ride_id = sample.ride_id
          AND participant.account_id = sample.account_id
        WHERE sample.ride_id = $1 AND sample.account_id = $2 AND consent.revoked_at IS NULL
          AND sample.captured_at >= GREATEST(consent.granted_at, participant.joined_at)
          AND sample.captured_at BETWEEN clock_timestamp() - interval '30 days' AND clock_timestamp()
          AND sample.received_at >= clock_timestamp() - interval '30 days'
        ORDER BY sample.captured_at DESC, sample.received_at DESC, sample.sample_id DESC LIMIT 1
        FOR SHARE OF sample, consent
      `, [context.rideId, context.accountId])).rows[0];
      const created = (await client.query<EmergencyRow>(`
        INSERT INTO ride_emergencies (ride_id, triggered_by, request_key, location_sample_id)
        VALUES ($1, $2, $3, $4) RETURNING *
      `, [context.rideId, context.accountId, selectedKey, latest?.sample_id ?? null])).rows[0];
      if (!created) throw new Error("Emergency insert has no receipt");
      await client.query(`
        WITH eligible AS (
          SELECT participant.account_id FROM ride_participants AS participant
          JOIN community_memberships AS membership ON membership.community_id = $3
            AND membership.account_id = participant.account_id
          JOIN accounts AS account ON account.id = participant.account_id AND account.state = 'active'
          WHERE participant.ride_id = $2 AND participant.left_at IS NULL AND participant.account_id <> $4
          FOR SHARE OF participant, membership, account
        )
        INSERT INTO ride_emergency_recipients (emergency_id, ride_id, account_id)
        SELECT $1, $2, eligible.account_id FROM eligible
      `, [created.id, context.rideId, context.communityId, context.accountId]);
      fresh = context;
      return output(created);
    });
    // Only a new SOS: a retried request key changes nothing.
    if (fresh) {
      this.signals?.emit(fresh.rideId, "sos");
      this.push?.notify({ type: "sos", communityId: fresh.communityId, rideId: fresh.rideId, actorAccountId: fresh.accountId });
    }
    return record;
  }

  history(authorization: unknown, communityId: unknown, rideId: unknown, after?: unknown) {
    const selectedRide = identifier(rideId);
    const cursor = after === undefined ? null : identifier(after);
    return this.communities.withMembership(authorization, communityId, async (client, context) => {
      const joined = (await client.query(`
        SELECT 1 FROM rides AS ride
        JOIN ride_participants AS participant ON participant.ride_id = ride.id
        WHERE ride.id = $1 AND ride.community_id = $2 AND ride.state = 'completed'
          AND participant.account_id = $3
        FOR SHARE OF ride, participant
      `, [selectedRide, context.communityId, context.accountId])).rows[0];
      if (!joined) throw new NotFoundException("Emergency history is unavailable");
      const result = await client.query<EmergencyRow>(`
        SELECT emergency.* FROM ride_emergencies AS emergency
        WHERE emergency.ride_id = $1
          AND ($2::uuid IS NULL OR (emergency.triggered_at, emergency.id) < (
            SELECT prior.triggered_at, prior.id FROM ride_emergencies AS prior
            WHERE prior.ride_id = $1 AND prior.id = $2))
        ORDER BY emergency.triggered_at DESC, emergency.id DESC LIMIT 51
      `, [selectedRide, cursor]);
      const emergencies: readonly RideEmergencyRecord[] = Object.freeze(result.rows.slice(0, 50).map(output));
      return Object.freeze({ rideId: selectedRide, emergencies,
        nextCursor: result.rows.length > 50 ? emergencies[49].id : null });
    });
  }

  listActive(authorization: unknown, communityId: unknown, rideId: unknown, after?: unknown) {
    const cursor = after === undefined ? null : identifier(after);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const result = await client.query<EmergencyRow>(`
        SELECT emergency.*,
          CASE WHEN emergency.triggered_by = $3 THEN 'trigger'
            WHEN EXISTS (SELECT 1 FROM ride_emergency_recipients AS recipient
              WHERE recipient.emergency_id = emergency.id AND recipient.account_id = $3) THEN 'recipient'
            ELSE 'other' END AS viewer_relation
        FROM ride_emergencies AS emergency
        WHERE emergency.ride_id = $1 AND emergency.resolved_at IS NULL
          AND ($2::uuid IS NULL OR (emergency.triggered_at, emergency.id) < (
            SELECT prior.triggered_at, prior.id FROM ride_emergencies AS prior
            WHERE prior.ride_id = $1 AND prior.id = $2))
        ORDER BY emergency.triggered_at DESC, emergency.id DESC LIMIT 51
        FOR SHARE OF emergency
      `, [context.rideId, cursor, context.accountId]);
      const rows = result.rows.slice(0, 50);
      const linked = rows.filter((row) => row.location_sample_id !== null).map((row) => row.id);
      const locations = linked.length ? (await client.query<LocationRow>(`
        SELECT emergency.id AS emergency_id, sample.latitude, sample.longitude, sample.accuracy_m, sample.captured_at
        FROM ride_emergencies AS emergency
        JOIN ride_location_samples AS sample ON sample.sample_id = emergency.location_sample_id
          AND sample.ride_id = emergency.ride_id AND sample.account_id = emergency.triggered_by
        JOIN ride_location_consents AS consent ON consent.ride_id = sample.ride_id
          AND consent.account_id = sample.account_id
        JOIN ride_participants AS participant ON participant.ride_id = sample.ride_id
          AND participant.account_id = sample.account_id
        JOIN rides AS ride ON ride.id = emergency.ride_id
        JOIN community_memberships AS membership ON membership.community_id = ride.community_id
          AND membership.account_id = sample.account_id
        JOIN accounts AS account ON account.id = sample.account_id AND account.state = 'active'
        WHERE emergency.id = ANY($1::uuid[]) AND emergency.ride_id = $2 AND emergency.resolved_at IS NULL
          AND consent.revoked_at IS NULL AND participant.left_at IS NULL
          AND sample.captured_at >= GREATEST(consent.granted_at, participant.joined_at)
          AND sample.captured_at <= emergency.triggered_at
          AND sample.captured_at >= clock_timestamp() - interval '30 days'
          AND sample.received_at >= clock_timestamp() - interval '30 days'
        FOR SHARE OF emergency, sample, consent, participant, membership, account
      `, [linked, context.rideId])).rows : [];
      const byEmergency = new Map(locations.map((row) => [row.emergency_id, row]));
      const emergencies: readonly ActiveEmergencyStatus[] = Object.freeze(rows.map((row) => {
        const location = byEmergency.get(row.id);
        return Object.freeze({ ...output(row), viewerRelation: row.viewer_relation!, location: location ? Object.freeze({ latitude: Number(location.latitude),
          longitude: Number(location.longitude), accuracyM: Number(location.accuracy_m), capturedAt: location.captured_at.toISOString() }) : null });
      }));
      return Object.freeze({ rideId: context.rideId, emergencies,
        nextCursor: result.rows.length > 50 ? emergencies[49].id : null });
    });
  }

  async acknowledgeForeground(authorization: unknown, communityId: unknown, rideId: unknown, emergencyIds: unknown) {
    if (!Array.isArray(emergencyIds) || emergencyIds.length < 1 || emergencyIds.length > 50) {
      throw new BadRequestException("Emergency acknowledgement selection is invalid");
    }
    const selected = emergencyIds.map(identifier);
    if (new Set(selected).size !== selected.length) throw new BadRequestException("Emergency acknowledgement selection is invalid");
    let acknowledgedRide = undefined as string | undefined;
    const receipt = await this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const updated = await client.query(`
        UPDATE ride_emergency_recipients AS recipient
          SET foreground_acknowledged_at = COALESCE(recipient.foreground_acknowledged_at, clock_timestamp())
        WHERE recipient.ride_id = $1 AND recipient.account_id = $2 AND recipient.emergency_id = ANY($3::uuid[])
      `, [context.rideId, context.accountId, selected]);
      if (updated.rowCount !== selected.length) throw new NotFoundException("Emergency acknowledgement target is unavailable");
      acknowledgedRide = context.rideId;
      return Object.freeze({ emergencyIds: Object.freeze(selected) });
    });
    // The rider who raised the SOS sees how many riders have seen it.
    if (acknowledgedRide) this.signals?.emit(acknowledgedRide, "sos");
    return receipt;
  }

  receiptSummary(authorization: unknown, communityId: unknown, rideId: unknown, emergencyId: unknown) {
    const selectedEmergency = identifier(emergencyId);
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const own = (await client.query(`
        SELECT 1 FROM ride_emergencies
        WHERE id = $1 AND ride_id = $2 AND triggered_by = $3
        FOR SHARE
      `, [selectedEmergency, context.rideId, context.accountId])).rows[0];
      if (!own) throw new NotFoundException("Emergency receipt summary is unavailable");
      const counts = (await client.query<{ intended: string; acknowledged: string }>(`
        SELECT count(*)::text AS intended,
          count(foreground_acknowledged_at)::text AS acknowledged
        FROM ride_emergency_recipients WHERE emergency_id = $1 AND ride_id = $2
      `, [selectedEmergency, context.rideId])).rows[0];
      const intended = BigInt(counts.intended), acknowledged = BigInt(counts.acknowledged);
      if (intended > BigInt(Number.MAX_SAFE_INTEGER) || acknowledged > intended) {
        throw new ServiceUnavailableException("Emergency receipt summary is unavailable");
      }
      return Object.freeze({ emergencyId: selectedEmergency, intendedRecipients: Number(intended),
        foregroundAcknowledgedRecipients: Number(acknowledged) });
    });
  }

  async resolve(authorization: unknown, communityId: unknown, rideId: unknown, emergencyId: unknown): Promise<RideEmergencyRecord> {
    const selectedRide = identifier(rideId), selectedEmergency = identifier(emergencyId);
    let resolvedRide = undefined as string | undefined;
    const record = await this.communities.withMembership(authorization, communityId, async (client, context) => {
      if (context.role !== "Leader" && context.role !== "Co-leader") {
        throw new ForbiddenException("Emergency resolution requires current management role");
      }
      const prior = (await client.query<EmergencyRow>(`
        SELECT emergency.* FROM ride_emergencies AS emergency
        JOIN rides AS ride ON ride.id = emergency.ride_id
        WHERE emergency.id = $1 AND emergency.ride_id = $2 AND ride.community_id = $3
        FOR UPDATE OF emergency
      `, [selectedEmergency, selectedRide, context.communityId])).rows[0];
      if (!prior) throw new NotFoundException("Emergency is unavailable");
      if (prior.resolved_at) return output(prior);
      const resolved = (await client.query<EmergencyRow>(`
        UPDATE ride_emergencies SET resolved_by = $1, resolved_at = clock_timestamp()
        WHERE id = $2 RETURNING *
      `, [context.accountId, selectedEmergency])).rows[0];
      if (!resolved) throw new Error("Emergency resolution has no receipt");
      resolvedRide = resolved.ride_id;
      return output(resolved);
    });
    if (resolvedRide) this.signals?.emit(resolvedRide, "sos");
    return record;
  }
}
