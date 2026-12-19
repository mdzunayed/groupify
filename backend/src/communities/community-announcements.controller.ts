import { BadRequestException, Body, Controller, Get, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { pageCursor } from "../http/page-cursor";
import { CommunityAnnouncementsService, type CommunityAnnouncement } from "./community-announcements.service";

function respond(announcement: CommunityAnnouncement) {
  return { id: announcement.id, title: announcement.title, body: announcement.body, createdAt: announcement.createdAt,
    author: { accountId: announcement.author.accountId, displayName: announcement.author.displayName, role: announcement.author.role } };
}

/** Community announcements (ADR-081): Leaders and Co-leaders post, every member reads. */
@Controller("v1/communities/:communityId/announcements")
export class CommunityAnnouncementsController {
  constructor(private readonly announcements: CommunityAnnouncementsService) {}

  @Get()
  async list(@Param("communityId") communityId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const page = await this.announcements.list(request.headers.authorization, communityId, pageCursor(request));
    response.setHeader("Cache-Control", "no-store");
    return { announcements: page.announcements.map(respond), nextCursor: page.nextCursor };
  }

  @Post()
  async post(@Param("communityId") communityId: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Announcements require JSON");
    }
    if (request.url?.includes("?")) throw new BadRequestException("Announcement request is invalid");
    const announcement = await this.announcements.post(request.headers.authorization, communityId, body);
    response.setHeader("Cache-Control", "no-store");
    return respond(announcement);
  }
}
