import { Controller, Get, Param, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { RideEmergencyLedgerService } from "./ride-emergency-ledger.service";

@Controller("v1/communities/:communityId/rides/:rideId/emergencies")
export class RideEmergencyStatusController {
  constructor(private readonly emergencies: RideEmergencyLedgerService) {}

  @Get("active")
  async active(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.emergencies.listActive(request.headers.authorization, communityId, rideId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return page;
  }
}
