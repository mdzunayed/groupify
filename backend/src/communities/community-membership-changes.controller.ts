import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { CommunityMembershipChangesService } from "./community-membership-changes.service";

/** A command that takes no input: no query, and no body or an empty JSON object. */
function noInput(request: IncomingMessage, body: unknown, what: string) {
  const hasBody = Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined;
  if (hasBody && request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new UnsupportedMediaTypeException(`${what} requires JSON`);
  }
  if (request.url?.includes("?") || (body !== undefined && (!body || typeof body !== "object" || Array.isArray(body) || Object.keys(body).length !== 0))) {
    throw new BadRequestException(`${what} takes no input`);
  }
}

/** Leaving a community, removing a member and making invite codes (ADR-085). */
@Controller("v1/communities/:communityId")
export class CommunityMembershipChangesController {
  constructor(private readonly changes: CommunityMembershipChangesService) {}

  @Post("leave")
  @HttpCode(204)
  async leave(@Param("communityId") communityId: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    noInput(request, body, "Leaving a community");
    await this.changes.leave(request.headers.authorization, communityId);
    response.setHeader("Cache-Control", "no-store");
  }

  @Delete("members/:accountId")
  @HttpCode(204)
  async remove(@Param("communityId") communityId: string, @Param("accountId") accountId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    noInput(request, body, "Removing a member");
    await this.changes.remove(request.headers.authorization, communityId, accountId);
    response.setHeader("Cache-Control", "no-store");
  }

  @Post("invitations")
  @HttpCode(201)
  async invite(@Param("communityId") communityId: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    noInput(request, body, "Making an invite code");
    const invitation = await this.changes.invite(request.headers.authorization, communityId);
    response.setHeader("Cache-Control", "no-store");
    return { code: invitation.code, expiresAt: invitation.expiresAt.toISOString() };
  }
}

/** Seeing and accepting an invite code (ADR-085). The code is the path's last part, as the rider typed or pasted it. */
@Controller("v1/invitations/:code")
export class CommunityInvitationController {
  constructor(private readonly changes: CommunityMembershipChangesService) {}

  @Get()
  async preview(@Param("code") code: string, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    noInput(request, undefined, "An invite code");
    const invited = await this.changes.preview(request.headers.authorization, code);
    response.setHeader("Cache-Control", "no-store");
    return { communityId: invited.communityId, name: invited.name, description: invited.description, memberCount: invited.memberCount,
      expiresAt: invited.expiresAt.toISOString(), joined: invited.joined };
  }

  @Post("accept")
  @HttpCode(200)
  async accept(@Param("code") code: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    noInput(request, body, "Accepting an invite code");
    const joined = await this.changes.accept(request.headers.authorization, code);
    response.setHeader("Cache-Control", "no-store");
    return { id: joined.id, name: joined.name, role: joined.role, memberCount: joined.memberCount, description: joined.description,
      visibility: joined.visibility };
  }
}
