import { BadRequestException, Body, Controller, Param, Post, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { CommunityCreationService } from "./community-creation.service";
import { CommunityDescriptionService } from "./community-description.service";

@Controller("v1/communities")
export class CommunitiesController {
  constructor(private readonly communities: CommunityCreationService, private readonly descriptions: CommunityDescriptionService) {}

  @Post()
  async create(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Community creation requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).length !== 1 || Object.keys(body)[0] !== "name") {
      throw new BadRequestException("Community creation accepts only a name");
    }
    const key = request.headers["idempotency-key"];
    const name = (body as { name: unknown }).name;
    const created = key === undefined
      ? await this.communities.create(request.headers.authorization, name)
      : await this.communities.create(request.headers.authorization, name, key);
    response.setHeader("Cache-Control", "no-store");
    return { id: created.id, name: created.name, role: created.role };
  }

  @Put(":communityId/description")
  async describe(@Param("communityId") communityId: string, @Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Community description requires JSON");
    }
    if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
        Object.keys(body).length !== 1 || Object.keys(body)[0] !== "description") {
      throw new BadRequestException("Community description accepts only a description");
    }
    const value = await this.descriptions.replace(request.headers.authorization, communityId, (body as { description: unknown }).description);
    response.setHeader("Cache-Control", "no-store");
    return { id: value.id, description: value.description };
  }
}
