import { Controller, Get, Param, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { RideEventsService } from "./ride-events.service";

@Controller("v1/communities/:communityId/ride-events")
export class RideEventsController {
  constructor(private readonly events: RideEventsService) {}

  @Get()
  async list(@Param("communityId") communityId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    const value = await this.events.list(request.headers.authorization, communityId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { events: value.events, nextCursor: value.nextCursor, hasMore: value.hasMore };
  }
}
