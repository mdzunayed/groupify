import { BadRequestException, Body, Controller, Get, Param, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { RideRouteService, stopResponse, type RideRoute } from "./ride-route.service";

@Controller("v1/communities/:communityId/rides/:rideId/route")
export class RideRoutesController {
  constructor(private readonly routes: RideRouteService) {}

  private respond(response: ServerResponse, route: RideRoute) {
    response.setHeader("Cache-Control", "no-store");
    return { id: route.id, communityId: route.communityId, revision: route.revision,
      destination: route.destination === null ? null : stopResponse(route.destination), breakpoints: route.breakpoints.map(stopResponse),
      road: route.road === null ? null : { mode: route.road.mode,
        legs: route.road.legs.map((leg) => ({ distanceMeters: leg.distanceMeters, points: leg.points })) } };
  }

  @Get()
  async get(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Ride route request is invalid");
    }
    return this.respond(response, await this.routes.get(request.headers.authorization, communityId, rideId));
  }

  @Put()
  async replace(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() input: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Ride routes require JSON");
    }
    if (request.url?.includes("?")) throw new BadRequestException("Ride route request is invalid");
    return this.respond(response, await this.routes.replace(request.headers.authorization, communityId, rideId, input));
  }
}
