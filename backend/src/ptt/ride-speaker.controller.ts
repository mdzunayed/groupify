import { BadRequestException, Body, Controller, Get, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { claimView, SpeakerSlotService } from "./speaker-slot.service";

function requireJson(request: IncomingMessage, label: string): void {
  if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new UnsupportedMediaTypeException(`${label} requires JSON`);
  }
}

function exactKeys(body: unknown, keys: readonly string[]): body is Record<string, unknown> {
  return !!body && typeof body === "object" && !Array.isArray(body) &&
    Object.keys(body).sort().join(",") === [...keys].sort().join(",");
}

/**
 * Floor control for a ride's push-to-talk channel: who holds the single speaker slot, taking it and giving it back.
 * This is control state only. No audio is carried, so holding the floor does not mean anyone hears the speaker.
 */
@Controller("v1/communities/:communityId/rides/:rideId/speaker")
export class RideSpeakerController {
  constructor(private readonly slots: SpeakerSlotService) {}

  @Get()
  async current(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 ||
        request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Ride speaker request is invalid");
    }
    const value = await this.slots.current(request.headers.authorization, communityId, rideId);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }

  @Post("claim")
  @HttpCode(200)
  async claim(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    requireJson(request, "Ride speaker claim");
    if (request.url?.includes("?") || !exactKeys(body, ["sessionId"])) throw new BadRequestException("Ride speaker claim is invalid");
    const claim = await this.slots.claim(request.headers.authorization, communityId, rideId, body.sessionId);
    response.setHeader("Cache-Control", "no-store");
    return claimView(claim);
  }

  @Post("release")
  @HttpCode(200)
  async release(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    requireJson(request, "Ride speaker release");
    if (request.url?.includes("?") || !exactKeys(body, ["fence", "sessionId"])) {
      throw new BadRequestException("Ride speaker release is invalid");
    }
    const value = await this.slots.release(request.headers.authorization, communityId, rideId, body.sessionId, body.fence);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }
}
