import { BadRequestException, Body, Controller, HttpCode, Param, Post, Req, Res, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";

import { LocationSampleService } from "./location-sample.service";

@Controller("v1/communities/:communityId/rides/:rideId/location-samples")
export class LocationSampleController {
  constructor(private readonly samples: LocationSampleService) {}

  @Post()
  @HttpCode(200)
  async upload(@Param("communityId") communityId: string, @Param("rideId") rideId: string, @Body() body: unknown,
    @Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new UnsupportedMediaTypeException("Location samples require JSON");
    }
    if (request.url?.includes("?")) throw new BadRequestException("Location sample request is invalid");
    const value = await this.samples.upload(request.headers.authorization, communityId, rideId, body);
    response.setHeader("Cache-Control", "no-store");
    return value;
  }
}
