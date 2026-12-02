import { BadRequestException, Body, Controller, Delete, Get, HttpCode, Patch, Post, Put, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { ProfileTextService, type ProfileText } from "./profile-text.service";
import { ProfilePhotoService } from "./profile-photo.service";

@Controller("v1/me/profile")
export class ProfilesController {
  constructor(private readonly profiles: ProfileTextService, private readonly photos: ProfilePhotoService) {}

  private request(request: IncomingMessage, json = false) {
    if (request.url?.includes("?")) throw new BadRequestException("Profile query parameters are unsupported");
    if (json && request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Profile writes require JSON");
    }
    return request.headers.authorization;
  }

  private response(response: ServerResponse, profile: ProfileText) {
    response.setHeader("Cache-Control", "no-store");
    response.setHeader("ETag", `"profile-${profile.profileId}-${profile.version}"`);
    return profile;
  }

  @Get()
  async get(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.response(response, await this.profiles.get(this.request(request)));
  }

  @Post()
  async create(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.response(response, await this.profiles.create(this.request(request, true), body));
  }

  @Patch()
  async update(@Body() body: unknown, @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    return this.response(response, await this.profiles.update(this.request(request, true), request.headers["if-match"], body));
  }

  @Get("photo")
  async getPhoto(@Req() request: IncomingMessage, @Res() response: ServerResponse) {
    const photo = await this.photos.get(this.request(request));
    response.statusCode = 200;
    response.setHeader("Cache-Control", "no-store");
    response.setHeader("Content-Type", "image/png");
    response.setHeader("Content-Length", photo.png_bytes.length);
    response.setHeader("ETag", `"photo-${photo.digest}"`);
    response.end(photo.png_bytes);
  }

  @Put("photo")
  async putPhoto(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    const result = await this.photos.put(this.request(request), request);
    response.setHeader("Cache-Control", "no-store");
    return { updated: true, digest: result.digest };
  }

  @Delete("photo")
  @HttpCode(204)
  async deletePhoto(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (Number(request.headers["content-length"] ?? 0) > 0 || request.headers["transfer-encoding"] !== undefined) {
      throw new BadRequestException("Picture deletion has no body");
    }
    await this.photos.remove(this.request(request));
    response.setHeader("Cache-Control", "no-store");
  }
}
