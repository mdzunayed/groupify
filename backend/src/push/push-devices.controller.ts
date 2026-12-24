import { BadRequestException, Body, Controller, Delete, HttpCode, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { PushDevicesService } from "./push-devices.service";

function input(request: IncomingMessage, body: unknown, keys: string): Record<string, unknown> {
  if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new UnsupportedMediaTypeException("Push device requests require JSON");
  }
  if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
      Object.keys(body).sort().join(",") !== keys) {
    throw new BadRequestException("Push device request is invalid");
  }
  return body as Record<string, unknown>;
}

/** Registers and forgets the phone that receives notifications for the signed-in rider (ADR-083). */
@Controller("v1/me/push-device")
export class PushDevicesController {
  constructor(private readonly devices: PushDevicesService) {}

  @Put()
  @HttpCode(204)
  async register(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const value = input(request, body, "platform,token");
    await this.devices.register(request.headers.authorization, value.token, value.platform);
    response.setHeader("Cache-Control", "no-store");
  }

  @Delete()
  @HttpCode(204)
  async remove(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const value = input(request, body, "token");
    await this.devices.remove(request.headers.authorization, value.token);
    response.setHeader("Cache-Control", "no-store");
  }
}
