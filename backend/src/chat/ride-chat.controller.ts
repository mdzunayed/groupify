import { BadRequestException, Body, Controller, Get, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { RideChatService } from "./ride-chat.service";

function sendInput(request: IncomingMessage, body: unknown): Record<string, unknown> {
  if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new UnsupportedMediaTypeException("Ride chat requires JSON");
  }
  if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
      Object.keys(body).sort().join(",") !== "requestKey,text") {
    throw new BadRequestException("Chat send request is invalid");
  }
  return body as Record<string, unknown>;
}

function receiptInput(request: IncomingMessage, body: unknown): Record<string, unknown> {
  if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new UnsupportedMediaTypeException("Ride chat requires JSON");
  }
  if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
      Object.keys(body).sort().join(",") !== "messageIds,status") {
    throw new BadRequestException("Chat receipt request is invalid");
  }
  return body as Record<string, unknown>;
}

@Controller("v1/communities/:communityId/rides/:rideId/messages")
export class RideChatController {
  constructor(private readonly chat: RideChatService) {}

  @Get()
  async page(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Chat page request is invalid");
    }
    const url = new URL(request.url ?? "", "http://localhost");
    const entries = [...url.searchParams.entries()];
    if (entries.length > 1 || entries.some(([key, value]) => !((key === "after" && value) || (key === "latest" && value === "1")))) {
      throw new BadRequestException("Chat page request is invalid");
    }
    const value = entries[0]?.[0] === "latest"
      ? await this.chat.latest(request.headers.authorization, communityId, rideId)
      : await this.chat.page(request.headers.authorization, communityId, rideId, entries[0]?.[1]);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }

  @Post()
  @HttpCode(200)
  async send(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const value = sendInput(request, body);
    const message = await this.chat.send(request.headers.authorization, communityId, rideId, value.requestKey, value.text);
    response.setHeader("Cache-Control", "no-store");
    return { message };
  }

  @Post("announcements")
  @HttpCode(200)
  async announce(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const value = sendInput(request, body);
    const message = await this.chat.announce(request.headers.authorization, communityId, rideId, value.requestKey, value.text);
    response.setHeader("Cache-Control", "no-store");
    return { message };
  }

  @Post("receipts")
  @HttpCode(200)
  async acknowledge(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const value = receiptInput(request, body);
    const receipt = await this.chat.acknowledge(request.headers.authorization, communityId, rideId, value.messageIds, value.status);
    response.setHeader("Cache-Control", "no-store");
    return receipt;
  }

  @Get(":messageId/receipts")
  async receiptSummary(@Param("communityId") communityId: string, @Param("rideId") rideId: string,
    @Param("messageId") messageId: string, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 ||
        request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Chat receipt request is invalid");
    }
    const summary = await this.chat.receiptSummary(request.headers.authorization, communityId, rideId, messageId);
    response.setHeader("Cache-Control", "no-store");
    return summary;
  }
}
