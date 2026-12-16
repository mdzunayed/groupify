import { Controller, Get, Param, Req, Res } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { CommunityMembersService } from "./community-members.service";

@Controller("v1/communities/:communityId/members")
export class CommunityMembersController {
  constructor(private readonly members: CommunityMembersService) {}

  @Get()
  async list(@Param("communityId") communityId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.members.list(request.headers.authorization, communityId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { members: page.members.map((member) => ({ accountId: member.accountId, displayName: member.displayName, role: member.role,
      photoDigest: member.photoDigest })), nextCursor: page.nextCursor };
  }

  @Get(":accountId/photo")
  async photo(@Param("communityId") communityId: string, @Param("accountId") accountId: string, @Req() request: IncomingMessage,
    @Res() response: ServerResponse) {
    const photo = await this.members.photo(request.headers.authorization, communityId, accountId);
    response.statusCode = 200;
    response.setHeader("Cache-Control", "no-store");
    response.setHeader("Content-Type", "image/png");
    response.setHeader("Content-Length", photo.png_bytes.length);
    response.setHeader("ETag", `"photo-${photo.digest}"`);
    response.end(photo.png_bytes);
  }
}
