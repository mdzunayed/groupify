import { BadRequestException, Controller, Get, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { MyRidesService, type RideCommunity } from "./my-rides.service";
import type { RideSummary } from "./ride-query.service";
import { stopResponse } from "./ride-route.service";

function ride(value: RideSummary) {
  return { id: value.id, communityId: value.communityId, mode: value.mode, scheduledFor: value.scheduledFor,
    title: value.title, vehicleType: value.vehicleType, state: value.state,
    createdAt: value.createdAt, startedAt: value.startedAt, endedAt: value.endedAt, joined: value.joined, going: value.going,
    participantCount: value.participantCount };
}

function community(value: RideCommunity) {
  return { id: value.id, name: value.name, role: value.role };
}

/** The rider's rides across all their communities (ADR-080). */
@Controller("v1/me/rides")
export class MyRidesController {
  constructor(private readonly rides: MyRidesService) {}

  @Get()
  async upcoming(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.rides.upcoming(request.headers.authorization, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { rides: page.rides.map((entry) => ({ ride: ride(entry.ride), community: community(entry.community) })),
      nextCursor: page.nextCursor };
  }

  @Get("history/stats")
  async statistics(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?")) throw new BadRequestException("Ride statistics selection is invalid");
    pageCursor(request);
    const value = await this.rides.statistics(request.headers.authorization);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }

  @Get("history")
  async history(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.rides.history(request.headers.authorization, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { rides: page.rides.map((entry) => ({ ride: ride(entry.ride), community: community(entry.community),
      durationSeconds: entry.durationSeconds, destination: entry.destination === null ? null : stopResponse(entry.destination),
      breakpointCount: entry.breakpointCount, distanceMeters: entry.distanceMeters })),
      nextCursor: page.nextCursor };
  }
}
