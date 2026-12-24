import { BadRequestException, Injectable, ServiceUnavailableException } from "@nestjs/common";
import { createHash } from "node:crypto";
import { AccessToken2, ServiceRtc } from "agora-token/src/AccessToken2";

import { ActiveRideAuthorizationService } from "../rides/active-ride-authorization.service";

/** How long a voice token lets a rider stay in the ride's channel, in seconds. The app renews it before then. */
export const joinSeconds = 600;
/** How long a token lets the floor holder publish audio. The holder renews it while speaking; nobody else gets it. */
export const publishSeconds = 30;

export type VoiceToken = Readonly<{ appId: string; channel: string; uid: number; token: string; canPublish: boolean; expiresAt: string;
  publishUntil: string | null }>;

/** Agora settings: GROUPIFY_AGORA_APP_ID and the server-only GROUPIFY_AGORA_APP_CERTIFICATE (ADR-084). */
export type VoiceSettings = Readonly<{ appId?: string; certificate?: string }>;

const agoraKey = /^[0-9a-f]{32}$/i;

/** The ride's Agora channel. Ride ids are UUIDs, so the name stays inside Agora's 64-byte, plain-character limit. */
export function voiceChannel(rideId: string): string {
  return `ride-${rideId.toLowerCase()}`;
}

/** A stable non-zero 32-bit Agora user id for one account's control session. */
export function voiceUid(accountId: string, sessionId: string): number {
  const value = createHash("sha256").update(`${accountId.toLowerCase()}:${sessionId.toLowerCase()}`).digest().readUInt32BE(0);
  return value === 0 ? 1 : value;
}

/**
 * Agora tokens for a ride's push-to-talk channel (ADR-084). Every active participant may join and listen. Only the
 * session that holds the floor (ADR-063) gets the right to publish audio, for 30 seconds at a time: when the floor
 * passes on, the next renewal comes without it, and Agora stops the old speaker's audio, whatever their app does. That
 * needs "co-host authentication" switched on in the Agora project.
 */
@Injectable()
export class VoiceTokenService {
  constructor(private readonly activeRides: ActiveRideAuthorizationService,
    private readonly settings: VoiceSettings = { appId: process.env.GROUPIFY_AGORA_APP_ID?.trim(),
      certificate: process.env.GROUPIFY_AGORA_APP_CERTIFICATE?.trim() },
    private readonly now: () => number = Date.now) {}

  get configured(): boolean {
    return agoraKey.test(this.settings.appId ?? "") && agoraKey.test(this.settings.certificate ?? "");
  }

  issue(authorization: unknown, communityId: unknown, rideId: unknown, sessionId: unknown): Promise<VoiceToken> {
    if (typeof sessionId !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sessionId)) {
      throw new BadRequestException("Voice session id is invalid");
    }
    if (!this.configured) throw new ServiceUnavailableException("Voice is not configured");
    const session = sessionId.toLowerCase();
    return this.activeRides.withParticipant(authorization, communityId, rideId, async (client, context) => {
      const holder = (await client.query<{ speaker_account_id: string | null; session_id: string | null }>(
        "SELECT speaker_account_id, session_id FROM ride_speaker_slots WHERE ride_id = $1", [context.rideId])).rows[0];
      const canPublish = holder?.speaker_account_id === context.accountId && holder.session_id === session;
      const channel = voiceChannel(context.rideId);
      const uid = voiceUid(context.accountId, session);
      const issued = Math.floor(this.now() / 1000);
      const token = new AccessToken2(this.settings.appId!, this.settings.certificate!, issued, joinSeconds);
      const rtc = new ServiceRtc(channel, uid);
      rtc.add_privilege(ServiceRtc.kPrivilegeJoinChannel, joinSeconds);
      // Video and data streams are never granted: push-to-talk is audio only.
      if (canPublish) rtc.add_privilege(ServiceRtc.kPrivilegePublishAudioStream, publishSeconds);
      token.add_service(rtc);
      const value = token.build();
      if (!value) throw new ServiceUnavailableException("Voice is not configured");
      return Object.freeze({ appId: this.settings.appId!, channel, uid, token: value, canPublish,
        expiresAt: new Date((issued + joinSeconds) * 1000).toISOString(),
        publishUntil: canPublish ? new Date((issued + publishSeconds) * 1000).toISOString() : null });
    });
  }
}
