import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Param, Post, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import type { CommunityMember } from "../communities/community-members.service";
import { pageCursor } from "../http/page-cursor";
import { RideQueryService, type RideSummary } from "./ride-query.service";
import { RideParticipationService } from "./ride-participation.service";
import { stopResponse } from "./ride-route.service";

function summary(ride: RideSummary) {
  return { id: ride.id, communityId: ride.communityId, mode: ride.mode, scheduledFor: ride.scheduledFor,
    title: ride.title, vehicleType: ride.vehicleType, state: ride.state,
    createdAt: ride.createdAt, startedAt: ride.startedAt, endedAt: ride.endedAt, joined: ride.joined, going: ride.going,
    participantCount: ride.participantCount };
}

@Controller("v1/communities/:communityId/rides")
export class RideWorkflowsController {
  constructor(private readonly queries: RideQueryService, private readonly participants: RideParticipationService) {}

  @Get()
  async list(@Param("communityId") communityId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.queries.list(request.headers.authorization, communityId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { role: page.role, rides: page.rides.map(summary), nextCursor: page.nextCursor };
  }

  @Get("history/stats")
  async statistics(@Param("communityId") communityId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?")) throw new BadRequestException("Ride statistics selection is invalid");
    pageCursor(request);
    const value = await this.queries.statistics(request.headers.authorization, communityId);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }

  @Get("history")
  async history(@Param("communityId") communityId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.queries.history(request.headers.authorization, communityId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { role: page.role, rides: page.rides.map((entry) => ({ ride: summary(entry.ride), durationSeconds: entry.durationSeconds,
      destination: entry.destination === null ? null : stopResponse(entry.destination), breakpointCount: entry.breakpointCount,
      distanceMeters: entry.distanceMeters })),
      nextCursor: page.nextCursor };
  }

  @Get(":rideId")
  async get(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?")) throw new BadRequestException("Ride selection is invalid");
    pageCursor(request);
    const value = await this.queries.get(request.headers.authorization, communityId, rideId);
    response.setHeader("Cache-Control", "no-store");
    return { role: value.role, ride: summary(value.ride) };
  }

  @Get(":rideId/participants")
  async participantList(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?")) throw new BadRequestException("Ride selection is invalid");
    pageCursor(request);
    const value = await this.queries.participants(request.headers.authorization, communityId, rideId);
    response.setHeader("Cache-Control", "no-store");
    const member = (entry: CommunityMember) => ({ accountId: entry.accountId, displayName: entry.displayName, role: entry.role,
      photoDigest: entry.photoDigest });
    return { participants: value.participants.map(member), others: value.others,
      plannedBy: value.plannedBy === null ? null : member(value.plannedBy) };
  }

  private async change(communityId: string, rideId: string, body: unknown, request: IncomingMessage, response: ServerResponse, joining: boolean) {
    const hasBody = Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined;
    if (hasBody && request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Ride participation requires JSON");
    }
    if (request.url?.includes("?") || (body !== undefined && (!body || typeof body !== "object" || Array.isArray(body) || Object.keys(body).length !== 0))) {
      throw new BadRequestException("Ride participation is invalid");
    }
    const result = joining
      ? await this.participants.join(request.headers.authorization, communityId, rideId)
      : await this.participants.leave(request.headers.authorization, communityId, rideId);
    response.setHeader("Cache-Control", "no-store");
    return { id: result.id, communityId: result.communityId, joined: result.joined, role: result.role };
  }

  @Post(":rideId/join")
  @HttpCode(200)
  join(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.change(communityId, rideId, body, request, response, true);
  }

  private async answer(communityId: string, rideId: string, body: unknown, request: IncomingMessage, response: ServerResponse, going: boolean) {
    const hasBody = Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined;
    if (hasBody && request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Ride going requires JSON");
    }
    if (request.url?.includes("?") || (body !== undefined && (!body || typeof body !== "object" || Array.isArray(body) || Object.keys(body).length !== 0))) {
      throw new BadRequestException("Ride going is invalid");
    }
    const result = await this.participants.going(request.headers.authorization, communityId, rideId, going);
    response.setHeader("Cache-Control", "no-store");
    return { id: result.id, communityId: result.communityId, going: result.going, participantCount: result.participantCount };
  }

  @Put(":rideId/going")
  @HttpCode(200)
  markGoing(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.answer(communityId, rideId, body, request, response, true);
  }

  @Delete(":rideId/going")
  @HttpCode(200)
  clearGoing(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.answer(communityId, rideId, body, request, response, false);
  }

  @Post(":rideId/leave")
  @HttpCode(200)
  leave(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.change(communityId, rideId, body, request, response, false);
  }
}
