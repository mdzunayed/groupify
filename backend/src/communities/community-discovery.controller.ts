import { BadRequestException, Body, Controller, Get, HttpCode, Param, Post, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { CommunityDiscoveryService } from "./community-discovery.service";

function hasBody(request: IncomingMessage) {
  return Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined;
}

/** Discover (ADR-083): the public communities an active rider is not in yet. Takes `q` and `after`, each at most once. */
@Controller("v1/discover/communities")
export class CommunityDiscoverController {
  constructor(private readonly discovery: CommunityDiscoveryService) {}

  @Get()
  async list(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const query = new URL(request.url ?? "/", "http://localhost").searchParams;
    if (Array.from(query.keys()).some((key) => key !== "q" && key !== "after") || query.getAll("q").length > 1 ||
        query.getAll("after").length > 1 || hasBody(request)) {
      throw new BadRequestException("Community search is invalid");
    }
    const page = await this.discovery.discover(request.headers.authorization, query.get("q") ?? undefined, query.get("after") ?? undefined);
    response.setHeader("Cache-Control", "no-store");
    return { communities: page.communities.map((community) => ({ id: community.id, name: community.name,
      description: community.description, memberCount: community.memberCount })), nextCursor: page.nextCursor };
  }
}

/** Joining a public community, and the Leader's choice of who may (ADR-083). */
@Controller("v1/communities/:communityId")
export class CommunityMembershipController {
  constructor(private readonly discovery: CommunityDiscoveryService) {}

  @Post("join")
  @HttpCode(200)
  async join(@Param("communityId") communityId: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (hasBody(request) && request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Joining a community requires JSON");
    }
    if (request.url?.includes("?") || (body !== undefined && (!body || typeof body !== "object" || Array.isArray(body) || Object.keys(body).length !== 0))) {
      throw new BadRequestException("Joining a community takes no input");
    }
    const joined = await this.discovery.join(request.headers.authorization, communityId);
    response.setHeader("Cache-Control", "no-store");
    return { id: joined.id, name: joined.name, role: joined.role, memberCount: joined.memberCount, description: joined.description,
      visibility: joined.visibility };
  }

  @Put("visibility")
  async visibility(@Param("communityId") communityId: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Community visibility requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).length !== 1 || Object.keys(body)[0] !== "visibility") {
      throw new BadRequestException("Community visibility accepts only a visibility");
    }
    const value = await this.discovery.setVisibility(request.headers.authorization, communityId, (body as { visibility: unknown }).visibility);
    response.setHeader("Cache-Control", "no-store");
    return { id: value.id, visibility: value.visibility };
  }
}
