import { Controller, Get, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { MyActivityService, type ActivityItem } from "./my-activity.service";

function item(value: ActivityItem) {
  return { id: value.id, kind: value.kind, occurredAt: value.occurredAt,
    community: { id: value.community.id, name: value.community.name, role: value.community.role },
    ride: value.ride === null ? null : { id: value.ride.id, title: value.ride.title },
    announcement: value.announcement === null ? null : { id: value.announcement.id, title: value.announcement.title },
    mine: value.mine };
}

/** The rider's community activity across all their communities (ADR-082). */
@Controller("v1/me/activity")
export class MyActivityController {
  constructor(private readonly activity: MyActivityService) {}

  @Get()
  async list(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.activity.list(request.headers.authorization, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { activity: page.activity.map(item), nextCursor: page.nextCursor };
  }
}
