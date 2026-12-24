import { BadRequestException, Body, Controller, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { VoiceTokenService } from "./voice-token.service";

/** Agora tokens for the ride's push-to-talk audio (ADR-084). */
@Controller("v1/communities/:communityId/rides/:rideId/voice")
export class RideVoiceController {
  constructor(private readonly voice: VoiceTokenService) {}

  @Post("token")
  @HttpCode(200)
  async token(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Voice token requests require JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).join(",") !== "sessionId") {
      throw new BadRequestException("Voice token request is invalid");
    }
    const value = await this.voice.issue(request.headers.authorization, communityId, rideId, (body as { sessionId: unknown }).sessionId);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }
}
