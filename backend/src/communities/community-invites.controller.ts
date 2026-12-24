import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { CommunityInvitesService } from "./community-invites.service";

/** Requests without a query string or a body. */
function bodyless(request: IncomingMessage) {
  if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
    throw new BadRequestException("Invite request is invalid");
  }
  return request.headers.authorization;
}

/** A community's invite code, for its Leaders and Co-leaders (ADR-079). */
@Controller("v1/communities/:communityId/invite")
export class CommunityInviteController {
  constructor(private readonly invites: CommunityInvitesService) {}

  @Get()
  async current(@Param("communityId") communityId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const invite = await this.invites.current(bodyless(request), communityId);
    response.setHeader("Cache-Control", "no-store");
    return { invite };
  }

  @Post()
  async create(@Param("communityId") communityId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const invite = await this.invites.create(bodyless(request), communityId);
    response.setHeader("Cache-Control", "no-store");
    return invite;
  }

  @Delete()
  @HttpCode(204)
  async revoke(@Param("communityId") communityId: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    await this.invites.revoke(bodyless(request), communityId);
    response.setHeader("Cache-Control", "no-store");
  }
}

/** Joining a community with its invite code (ADR-079). */
@Controller("v1/invites/join")
export class InviteJoinController {
  constructor(private readonly invites: CommunityInvitesService) {}

  @Post()
  @HttpCode(200)
  async join(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Joining requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).length !== 1 || Object.keys(body)[0] !== "code") {
      throw new BadRequestException("Joining accepts only a code");
    }
    const joined = await this.invites.join(request.headers.authorization, (body as { code: unknown }).code);
    response.setHeader("Cache-Control", "no-store");
    return { id: joined.id, name: joined.name, role: joined.role, alreadyMember: joined.alreadyMember };
  }
}
