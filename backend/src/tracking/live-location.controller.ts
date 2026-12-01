import { BadRequestException, Controller, Get, Param, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { LiveLocationService } from "./live-location.service";

@Controller("v1/communities/:communityId/rides/:rideId/locations")
export class LiveLocationController {
  constructor(private readonly locations: LiveLocationService) {}

  @Get()
  async page(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Location page request is invalid");
    }
    const url = new URL(request.url ?? "", "http://localhost");
    const entries = [...url.searchParams.entries()];
    if (entries.length > 1 || entries.some(([key, value]) => key !== "after" || !value)) {
      throw new BadRequestException("Location page request is invalid");
    }
    const value = await this.locations.page(request.headers.authorization, communityId, rideId, entries[0]?.[1]);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }
}
