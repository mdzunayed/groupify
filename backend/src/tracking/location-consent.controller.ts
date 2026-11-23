import { BadRequestException, Body, Controller, Get, Param, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { LocationConsentService, type LocationConsent } from "./location-consent.service";

@Controller("v1/communities/:communityId/rides/:rideId/location-consent")
export class LocationConsentController {
  constructor(private readonly consents: LocationConsentService) {}

  private respond(response: ServerResponse, value: LocationConsent) {
    response.setHeader("Cache-Control", "no-store");
    return { rideId: value.rideId, communityId: value.communityId, consented: value.consented };
  }

  @Get()
  async get(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Location consent request is invalid");
    }
    return this.respond(response, await this.consents.get(request.headers.authorization, communityId, rideId));
  }

  @Put()
  async set(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Location consent requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).join(",") !== "consented") throw new BadRequestException("Location consent request is invalid");
    return this.respond(response, await this.consents.set(request.headers.authorization, communityId, rideId,
      (body as Record<string, unknown>).consented));
  }
}
