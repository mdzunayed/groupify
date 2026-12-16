import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { stopResponse } from "./ride-route.service";
import { SavedRoutesService, type SavedRoute } from "./saved-routes.service";

function bodyless(request: IncomingMessage) {
  if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
    throw new BadRequestException("Saved route request is invalid");
  }
  return request.headers.authorization;
}

function respond(route: SavedRoute) {
  return { id: route.id, name: route.name, destination: route.destination === null ? null : stopResponse(route.destination),
    breakpoints: route.breakpoints.map(stopResponse),
    road: route.road === null ? null : { mode: route.road.mode,
      legs: route.road.legs.map((leg) => ({ distanceMeters: leg.distanceMeters, points: leg.points })) },
    createdAt: route.createdAt };
}

/** The rider's own saved routes (ADR-078). */
@Controller("v1/me/routes")
export class SavedRoutesController {
  constructor(private readonly routes: SavedRoutesService) {}

  @Get()
  async list(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const routes = await this.routes.list(bodyless(request));
    response.setHeader("Cache-Control", "no-store");
    return { routes: routes.map(respond) };
  }

  @Post()
  async save(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Saved routes require JSON");
    }
    if (request.url?.includes("?")) throw new BadRequestException("Saved route request is invalid");
    const route = await this.routes.save(request.headers.authorization, body);
    response.setHeader("Cache-Control", "no-store");
    return respond(route);
  }

  @Delete(":routeId")
  @HttpCode(204)
  async remove(@Param("routeId") routeId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    await this.routes.remove(bodyless(request), routeId);
    response.setHeader("Cache-Control", "no-store");
  }
}
