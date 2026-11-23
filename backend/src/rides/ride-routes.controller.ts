import { BadRequestException, Body, Controller, Get, Param, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { RideRouteService, type RideRoute } from "./ride-route.service";

@Controller("v1/communities/:communityId/rides/:rideId/route")
export class RideRoutesController {
  constructor(private readonly routes: RideRouteService) {}

  private respond(response: ServerResponse, route: RideRoute) {
    response.setHeader("Cache-Control", "no-store");
    return { id: route.id, communityId: route.communityId, revision: route.revision,
      destination: route.destination === null ? null : { latitude: route.destination.latitude, longitude: route.destination.longitude },
      breakpoints: route.breakpoints.map((point) => ({ latitude: point.latitude, longitude: point.longitude })) };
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
