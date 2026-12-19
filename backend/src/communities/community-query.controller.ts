import { Controller, Get, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { CommunityQueryService } from "./community-query.service";

@Controller("v1/me/communities")
export class CommunityQueryController {
  constructor(private readonly communities: CommunityQueryService) {}

  @Get()
  async list(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.communities.listMine(request.headers.authorization, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { communities: page.communities.map((community) => ({ id: community.id, name: community.name, role: community.role,
      memberCount: community.memberCount, description: community.description, visibility: community.visibility })), nextCursor: page.nextCursor };
  }
}
