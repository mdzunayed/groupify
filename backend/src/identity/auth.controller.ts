import { BadRequestException, Body, Controller, Get, HttpCode, Post, Req, Res, ServiceUnavailableException, UnsupportedMediaTypeException } from "@nestjs/common";
import type { IncomingMessage, ServerResponse } from "node:http";
import { isIP } from "node:net";

import { DevelopmentIdentityService } from "./development-identity.service";
import { AccountLifecycleCoordinator } from "../accounts/account-lifecycle-coordinator";

function input(request: IncomingMessage, body: unknown, fields: string): Record<string, unknown> {
  if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    throw new UnsupportedMediaTypeException("Authentication requires JSON");
  }
  if (request.url?.includes("?") || !body || typeof body !== "object" || Array.isArray(body) ||
      Object.keys(body).sort().join(",") !== fields) throw new BadRequestException("Authentication request is invalid");
  return body as Record<string, unknown>;
}
function noStore(response: ServerResponse) { response.setHeader("Cache-Control", "no-store"); }
function lifecycleEnabled() {
  if (process.env.GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED !== "true" ||
      !["development", "test"].includes(process.env.NODE_ENV ?? "")) {
    throw new ServiceUnavailableException("Development account lifecycle is unavailable");
  }
}
function deletionEnabled() {
  lifecycleEnabled();
  if (process.env.GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED !== "true") {
    throw new ServiceUnavailableException("Development account deletion is unavailable");
  }
}
function sourceAddress(request: IncomingMessage): string {
  const address = request.socket.remoteAddress;
  if (!address || !isIP(address)) throw new BadRequestException("Request source is invalid");
  return address;
}

@Controller("v1/auth")
export class AuthController {
  constructor(private readonly identity: DevelopmentIdentityService) {}

  @Post("register")
  @HttpCode(200)
  async register(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    const value = input(request, body, "displayName,password,username");
    const result = await this.identity.register({ username: value.username, displayName: value.displayName, password: value.password }, sourceAddress(request));
    noStore(response); return result;
  }

  @Post("login")
  @HttpCode(200)
  async login(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    const value = input(request, body, "password,username");
    const result = await this.identity.login({ username: value.username, password: value.password }, sourceAddress(request));
    noStore(response); return result;
  }

  @Post("verify")
  @HttpCode(200)
  async verify(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    const value = input(request, body, "challengeId,code");
    const result = await this.identity.verifyOtp({ challengeId: value.challengeId, code: value.code }, sourceAddress(request));
    noStore(response); return result;
  }

  @Get("session")
  async session(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 ||
        request.headers["transfer-encoding"] !== undefined) throw new BadRequestException("Session request is invalid");
    const result = await this.identity.current(request.headers.authorization);
    noStore(response); return result;
  }

  @Post("logout")
  @HttpCode(204)
  async logout(@Req() request: IncomingMessage, @Res({ passthrough: true }) response: ServerResponse) {
    if (request.url?.includes("?") || Number(request.headers["content-length"] ?? 0) > 0 ||
        request.headers["transfer-encoding"] !== undefined) throw new BadRequestException("Logout request is invalid");
    await this.identity.logout(request.headers.authorization);
    noStore(response);
  }

  @Post("deactivation/challenge")
  @HttpCode(200)
  async deactivationChallenge(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    lifecycleEnabled();
    const value = input(request, body, "password");
    const result = await this.identity.startDeactivationChallenge(request.headers.authorization, value.password, sourceAddress(request));
    noStore(response); return result;
  }

  @Post("deactivation/confirm")
  @HttpCode(200)
  async deactivationConfirm(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    lifecycleEnabled();
    const value = input(request, body, "challengeId,code");
    const cycle = await new AccountLifecycleCoordinator(this.identity).confirmDeactivation(
      request.headers.authorization, value.challengeId, value.code, sourceAddress(request));
    noStore(response); return { deactivated: true, recoveryUntil: cycle.recoveryUntil };
  }

  @Post("deletion/challenge")
  @HttpCode(200)
  async deletionChallenge(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    deletionEnabled();
    const value = input(request, body, "password");
    const result = await this.identity.startDeletionChallenge(request.headers.authorization, value.password, sourceAddress(request));
    noStore(response); return result;
  }

  @Post("deletion/confirm")
  @HttpCode(202)
  async deletionConfirm(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    deletionEnabled();
    const value = input(request, body, "challengeId,code");
    const cycle = await new AccountLifecycleCoordinator(this.identity).confirmDeletionRequest(
      request.headers.authorization, value.challengeId, value.code, sourceAddress(request));
    noStore(response); return { deactivated: true, erasurePending: true, recoveryUntil: cycle.recoveryUntil };
  }

  @Post("recovery/challenge")
  @HttpCode(200)
  async recoveryChallenge(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    lifecycleEnabled();
    const value = input(request, body, "password,username");
    const result = await this.identity.startRecoveryChallenge({ username: value.username, password: value.password }, sourceAddress(request));
    noStore(response); return result;
  }

  @Post("recovery/confirm")
  @HttpCode(200)
  async recoveryConfirm(@Body() body: unknown, @Req() request: IncomingMessage,
    @Res({ passthrough: true }) response: ServerResponse) {
    lifecycleEnabled();
    const value = input(request, body, "challengeId,code");
    await new AccountLifecycleCoordinator(this.identity).confirmRecovery(value.challengeId, value.code, sourceAddress(request));
    noStore(response); return { recovered: true };
  }
}
