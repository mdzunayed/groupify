import { BadRequestException, Body, Controller, Get, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { RideEmergencyLedgerService } from "./ride-emergency-ledger.service";

@Controller("v1/communities/:communityId/rides/:rideId/emergencies")
export class RideEmergencyStatusController {
  constructor(private readonly emergencies: RideEmergencyLedgerService) {}

  @Post()
  @HttpCode(200)
  async activate(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Emergency activation requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).join(",") !== "requestKey") {
      throw new BadRequestException("Emergency activation is invalid");
    }
    const emergency = await this.emergencies.activate(request.headers.authorization, communityId, rideId,
      (body as { requestKey?: unknown }).requestKey);
    response.setHeader("Cache-Control", "no-store");
    return Object.freeze({ emergency, deliveryStatus: "unconfirmed" as const });
  }

  @Get("history")
  async history(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.emergencies.history(request.headers.authorization, communityId, rideId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return page;
  }

  @Get("active")
  async active(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.emergencies.listActive(request.headers.authorization, communityId, rideId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return page;
  }

  @Post("receipts")
  @HttpCode(200)
  async acknowledgeForeground(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Emergency acknowledgement requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).join(",") !== "emergencyIds") {
      throw new BadRequestException("Emergency acknowledgement is invalid");
    }
    const ids = (body as { emergencyIds?: unknown }).emergencyIds;
    const value = await this.emergencies.acknowledgeForeground(request.headers.authorization, communityId, rideId, ids);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }

  @Get(":emergencyId/receipts")
  async receiptSummary(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Param("emergencyId") emergencyId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 ||
        request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Emergency receipt summary request is invalid");
    }
    const value = await this.emergencies.receiptSummary(request.headers.authorization, communityId, rideId, emergencyId);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }

  @Post(":emergencyId/resolve")
  @HttpCode(200)
  async resolve(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Param("emergencyId") emergencyId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const hasBody = Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined;
    if (hasBody && request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Emergency resolution requires JSON");
    }
    if (request.url?.includes("?") || (body !== undefined && (!body || typeof body !== "object" || Array.isArray(body) || Object.keys(body).length !== 0))) {
      throw new BadRequestException("Emergency resolution is invalid");
    }
    const value = await this.emergencies.resolve(request.headers.authorization, communityId, rideId, emergencyId);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }
}
