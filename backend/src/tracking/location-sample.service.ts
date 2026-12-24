import { BadRequestException, ConflictException, Injectable, Optional } from "@nestjs/common";

import { RideSignalsService } from "../realtime/ride-signals.service";

import { LocationConsentService } from "./location-consent.service";

type SampleInput = Readonly<{ sampleId: string; capturedAt: string; latitude: number; longitude: number; accuracyM: number }>;
type StoredSample = { captured_at: Date; received_at: Date; latitude: string; longitude: string; accuracy_m: string };
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const millisecondsIn30Days = 30 * 24 * 60 * 60 * 1000;

function sampleInput(value: unknown): SampleInput {
  if (!value || typeof value !== "object" || Array.isArray(value) ||
      Object.keys(value).sort().join(",") !== "accuracyM,capturedAt,latitude,longitude,sampleId") {
    throw new BadRequestException("Location sample is invalid");
  }
  const input = value as Record<string, unknown>;
  if (typeof input.sampleId !== "string" || !uuid.test(input.sampleId) || typeof input.capturedAt !== "string" ||
      !/^(?!0000)\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/.test(input.capturedAt) ||
      !Number.isFinite(Date.parse(input.capturedAt)) || new Date(input.capturedAt).toISOString() !== input.capturedAt ||
      typeof input.latitude !== "number" || !Number.isFinite(input.latitude) || Math.abs(input.latitude) > 90 ||
      typeof input.longitude !== "number" || !Number.isFinite(input.longitude) || Math.abs(input.longitude) > 180 ||
      typeof input.accuracyM !== "number" || !Number.isFinite(input.accuracyM) || input.accuracyM < 0 || input.accuracyM > 10000) {
    throw new BadRequestException("Location sample is invalid");
  }
  return Object.freeze({ sampleId: input.sampleId.toLowerCase(), capturedAt: input.capturedAt,
    latitude: Number(input.latitude.toFixed(6)), longitude: Number(input.longitude.toFixed(6)),
    accuracyM: Number(input.accuracyM.toFixed(2)) });
}

@Injectable()
export class LocationSampleService {
  constructor(private readonly consents: LocationConsentService, @Optional() private readonly signals?: RideSignalsService) {}

  async upload(authorization: unknown, communityId: unknown, rideId: unknown, body: unknown) {
    const input = sampleInput(body);
    let storedRide = undefined as string | undefined;
    const receipt = await this.consents.withConsent(authorization, communityId, rideId, async (client, context) => {
      const now = Date.now();
      const captured = Date.parse(input.capturedAt);
      const ride = (await client.query<{ started_at: Date }>("SELECT started_at FROM rides WHERE id = $1", [context.rideId])).rows[0];
      if (captured < context.consentGrantedAt.getTime() || captured < ride.started_at.getTime() ||
          captured < now - millisecondsIn30Days || captured > now + 60000) {
        throw new ConflictException("Location sample is outside the active consent window");
      }
      const inserted = await client.query<StoredSample>(`
        INSERT INTO ride_location_samples (ride_id, account_id, sample_id, captured_at, latitude, longitude, accuracy_m)
        VALUES ($1, $2, $3, $4, $5, $6, $7)
        ON CONFLICT (ride_id, account_id, sample_id) DO NOTHING
        RETURNING captured_at, received_at, latitude, longitude, accuracy_m
      `, [context.rideId, context.accountId, input.sampleId, input.capturedAt, input.latitude, input.longitude, input.accuracyM]);
      const stored = inserted.rows[0] ?? (await client.query<StoredSample>(`
        SELECT captured_at, received_at, latitude, longitude, accuracy_m FROM ride_location_samples
        WHERE ride_id = $1 AND account_id = $2 AND sample_id = $3
      `, [context.rideId, context.accountId, input.sampleId])).rows[0];
      if (!stored || stored.captured_at.toISOString() !== input.capturedAt || Number(stored.latitude) !== input.latitude ||
          Number(stored.longitude) !== input.longitude || Number(stored.accuracy_m) !== input.accuracyM) {
        throw new ConflictException("Location sample ID was already used");
      }
      if (inserted.rows[0]) storedRide = context.rideId;
      return Object.freeze({ sampleId: input.sampleId, receivedAt: stored.received_at.toISOString() });
    });
    if (storedRide) this.signals?.emit(storedRide, "locations");
    return receipt;
  }
}
