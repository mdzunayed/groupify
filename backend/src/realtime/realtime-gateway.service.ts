import { HttpException, Injectable, type OnModuleDestroy, type OnModuleInit } from "@nestjs/common";
import { HttpAdapterHost } from "@nestjs/core";
import { randomUUID } from "node:crypto";
import { STATUS_CODES, type IncomingMessage, type Server } from "node:http";
import type { Duplex } from "node:stream";
import WebSocket, { WebSocketServer, type RawData } from "ws";

import { AccountAuthorizationService } from "../accounts/account-authorization.service";
import { httpErrorBody } from "../http/http-error.filter";
import { requestIdFor } from "../http/request-id";
import { ActiveRideAuthorizationService } from "../rides/active-ride-authorization.service";
import { RideSignalsService, type RideTopic } from "./ride-signals.service";

const developmentPath = "/v1/development/events";
const eventsPath = "/v1/events";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Limits of the ride events socket (ADR-082). */
export const realtimeLimits = Object.freeze({
  ridesPerSocket: 4,
  socketsPerAccount: 5,
  queuedRequests: 8,
  pingEveryMs: 25_000,
  recheckEveryMs: 60_000,
});

type Subscription = { communityId: string; unsubscribe: () => void; checking: boolean };
type EventsPeer = {
  socket: WebSocket;
  authorization: string;
  accountId: string;
  rides: Map<string, Subscription>;
  queued: number;
  chain: Promise<void>;
  alive: boolean;
};

/**
 * The backend's WebSocket upgrades. `/v1/events` carries ride change hints to the app in every environment unless
 * GROUPIFY_WS_ENABLED=false (ADR-082). `/v1/development/events` keeps the development diagnostic protocol and is served only
 * with GROUPIFY_DEV_WS_ENABLED=true on development and test servers.
 */
@Injectable()
export class RealtimeGatewayService implements OnModuleInit, OnModuleDestroy {
  private server?: WebSocketServer;
  private httpServer?: Server;
  private developmentEnabled = false;
  private eventsEnabled = false;
  private readonly pending = new Set<Duplex>();
  private readonly peers = new Set<EventsPeer>();
  private readonly accountSockets = new Map<string, number>();
  private heartbeat?: NodeJS.Timeout;
  private recheck?: NodeJS.Timeout;
  private stopping = false;
  private readonly onUpgrade = (request: IncomingMessage, socket: Duplex, head: Buffer) => {
    socket.on("error", () => socket.destroy());
    this.pending.add(socket);
    socket.once("close", () => this.pending.delete(socket));
    void this.upgrade(request, socket, head).catch(() => this.reject(request, socket, 503));
  };

  constructor(private readonly adapterHost: HttpAdapterHost, private readonly accounts: AccountAuthorizationService,
    private readonly activeRides: ActiveRideAuthorizationService, private readonly signals: RideSignalsService) {}

  onModuleInit() {
    this.developmentEnabled = process.env.GROUPIFY_DEV_WS_ENABLED === "true" &&
      ["development", "test"].includes(process.env.NODE_ENV ?? "");
    this.eventsEnabled = process.env.GROUPIFY_WS_ENABLED !== "false";
    if (!this.developmentEnabled && !this.eventsEnabled) return;
    const server = new WebSocketServer({ noServer: true, maxPayload: 8192, perMessageDeflate: false });
    server.on("error", () => undefined);
    server.on("wsClientError", (_error, socket, request) => this.reject(request, socket, 400));
    server.on("headers", (headers, request) => {
      headers.push(`X-Request-Id: ${requestIdFor(request)}`, "Cache-Control: no-store");
    });
    this.server = server;
    this.httpServer = this.adapterHost.httpAdapter.getHttpServer() as Server;
    this.httpServer.on("upgrade", this.onUpgrade);
    if (this.eventsEnabled) {
      this.heartbeat = setInterval(() => this.ping(), realtimeLimits.pingEveryMs);
      this.heartbeat.unref();
      this.recheck = setInterval(() => this.recheckAll(), realtimeLimits.recheckEveryMs);
      this.recheck.unref();
    }
  }

  private async upgrade(request: IncomingMessage, socket: Duplex, head: Buffer) {
    if (this.stopping || !this.server) { this.reject(request, socket, 503); return; }
    // Credentials belong only in the Authorization header. Do not accept URL,
    // cookie or subprotocol tokens, and never reflect request material.
    const development = this.developmentEnabled && request.url === developmentPath;
    const events = this.eventsEnabled && request.url === eventsPath;
    if (!development && !events) { this.reject(request, socket, 404); return; }
    if (request.headers["sec-websocket-protocol"] !== undefined) { this.reject(request, socket, 400); return; }
    const authorization = request.headers.authorization;
    let accountId: string;
    try {
      accountId = await this.accounts.withActiveAccount(authorization, async (_client, account) => account.id);
    } catch (error) {
      this.reject(request, socket, this.authStatus(error));
      return;
    }
    if (this.stopping || socket.destroyed) { socket.destroy(); return; }
    if (events && (this.accountSockets.get(accountId) ?? 0) >= realtimeLimits.socketsPerAccount) {
      this.reject(request, socket, 429);
      return;
    }
    this.server.handleUpgrade(request, socket, head, (peer) => {
      this.pending.delete(socket);
      peer.on("error", () => undefined);
      if (development) this.serveDevelopment(peer, authorization);
      else this.serveEvents(peer, authorization as string, accountId);
      this.send(peer, "connected", requestIdFor(request));
    });
  }

  // ---------------------------------------------------------------- development diagnostic protocol

  private serveDevelopment(peer: WebSocket, authorization: unknown) {
    let busy = false;
    peer.on("message", (data: RawData, binary: boolean) => {
      if (busy) { peer.close(1008, "Request already in progress"); return; }
      busy = true;
      void this.developmentMessage(peer, authorization, data, binary).catch(() => peer.terminate()).finally(() => { busy = false; });
    });
    peer.once("close", () => peer.removeAllListeners("message"));
  }

  private async developmentMessage(peer: WebSocket, authorization: unknown, data: RawData, binary: boolean) {
    const message = this.parse(peer, data, binary);
    if (message === undefined) return;
    if (Object.keys(message).length !== 1 || message.event !== "check_account") {
      peer.close(1008, "Unsupported request");
      return;
    }
    try {
      // Connection establishment is not an ongoing authorization cache. Future
      // product messages must also check their own resource/participant/consent.
      await this.accounts.withActiveAccount(authorization, async () => undefined);
      this.send(peer, "account_checked", randomUUID());
    } catch (error) {
      const status = this.authStatus(error);
      peer.close(status === 503 ? 1013 : 1008, status === 503 ? "Service unavailable" : "Access denied");
    }
  }

  // ---------------------------------------------------------------- ride events protocol

  private serveEvents(socket: WebSocket, authorization: string, accountId: string) {
    const peer: EventsPeer = { socket, authorization, accountId, rides: new Map(), queued: 0, chain: Promise.resolve(), alive: true };
    this.peers.add(peer);
    this.accountSockets.set(accountId, (this.accountSockets.get(accountId) ?? 0) + 1);
    socket.on("pong", () => { peer.alive = true; });
    socket.on("message", (data: RawData, binary: boolean) => {
      // Requests run one after another; a client that queues too many is closed rather than growing the queue.
      if (peer.queued >= realtimeLimits.queuedRequests) { socket.close(1008, "Too many requests in progress"); return; }
      peer.queued += 1;
      peer.chain = peer.chain
        .then(() => this.eventsMessage(peer, data, binary))
        .catch(() => socket.terminate())
        .finally(() => { peer.queued -= 1; });
    });
    socket.once("close", () => {
      socket.removeAllListeners("message");
      this.peers.delete(peer);
      for (const subscription of peer.rides.values()) subscription.unsubscribe();
      peer.rides.clear();
      const count = (this.accountSockets.get(accountId) ?? 1) - 1;
      if (count <= 0) this.accountSockets.delete(accountId); else this.accountSockets.set(accountId, count);
    });
  }

  private async eventsMessage(peer: EventsPeer, data: RawData, binary: boolean) {
    if (peer.socket.readyState !== WebSocket.OPEN) return;
    const message = this.parse(peer.socket, data, binary);
    if (message === undefined) return;
    const keys = Object.keys(message).sort().join(",");
    if (message.event === "subscribe" && keys === "communityId,event,rideId" &&
        typeof message.communityId === "string" && uuid.test(message.communityId) &&
        typeof message.rideId === "string" && uuid.test(message.rideId)) {
      await this.subscribe(peer, message.communityId.toLowerCase(), message.rideId.toLowerCase());
      return;
    }
    if (message.event === "unsubscribe" && keys === "event,rideId" && typeof message.rideId === "string" && uuid.test(message.rideId)) {
      const rideId = message.rideId.toLowerCase();
      this.drop(peer, rideId);
      this.send(peer.socket, "unsubscribed", randomUUID(), { rideId });
      return;
    }
    peer.socket.close(1008, "Unsupported request");
  }

  private async subscribe(peer: EventsPeer, communityId: string, rideId: string) {
    if (!peer.rides.has(rideId) && peer.rides.size >= realtimeLimits.ridesPerSocket) {
      this.send(peer.socket, "subscribe_failed", randomUUID(), { rideId, status: 429 });
      return;
    }
    const status = await this.participantStatus(peer, communityId, rideId);
    if (status === undefined) return;
    if (status !== 200) { this.send(peer.socket, "subscribe_failed", randomUUID(), { rideId, status }); return; }
    if (peer.socket.readyState !== WebSocket.OPEN) return;
    if (!peer.rides.has(rideId)) {
      const unsubscribe = this.signals.subscribe(rideId, (changed, topics) => this.deliver(peer, changed, topics));
      peer.rides.set(rideId, { communityId, unsubscribe, checking: false });
    }
    this.send(peer.socket, "subscribed", randomUUID(), { rideId });
  }

  private deliver(peer: EventsPeer, rideId: string, topics: readonly RideTopic[]) {
    if (!peer.rides.has(rideId)) return;
    this.send(peer.socket, "ride_changed", randomUUID(), { rideId, topics: [...topics] });
    // Joining, leaving, starting and ending can change who may follow the ride.
    if (topics.includes("ride")) this.recheckRide(peer, rideId);
  }

  /**
   * 200 when the account still takes part in the active ride; otherwise the HTTP status the same read would answer.
   * Undefined when the account is no longer signed in or active: the socket is then closed.
   */
  private async participantStatus(peer: EventsPeer, communityId: string, rideId: string): Promise<number | undefined> {
    try {
      await this.activeRides.withParticipant(peer.authorization, communityId, rideId, async () => undefined);
      return 200;
    } catch (error) {
      const status = error instanceof HttpException ? error.getStatus() : 503;
      if (status === 401) { peer.socket.close(1008, "Access denied"); return undefined; }
      if (status === 403 && !(await this.accountActive(peer))) return undefined;
      return [400, 403, 404, 409].includes(status) ? status : 503;
    }
  }

  private async accountActive(peer: EventsPeer): Promise<boolean> {
    try {
      await this.accounts.withActiveAccount(peer.authorization, async () => undefined);
      return true;
    } catch (error) {
      const status = this.authStatus(error);
      if (status === 503) return true;
      peer.socket.close(1008, "Access denied");
      return false;
    }
  }

  private recheckRide(peer: EventsPeer, rideId: string) {
    const subscription = peer.rides.get(rideId);
    if (!subscription || subscription.checking) return;
    subscription.checking = true;
    void this.participantStatus(peer, subscription.communityId, rideId).then((status) => {
      subscription.checking = false;
      // A database outage keeps the subscription; the next check decides.
      if (status === undefined || status === 200 || status === 503) return;
      if (!peer.rides.has(rideId)) return;
      this.drop(peer, rideId);
      this.send(peer.socket, "unsubscribed", randomUUID(), { rideId, status });
    }, () => { subscription.checking = false; });
  }

  private recheckAll() {
    for (const peer of this.peers) for (const rideId of peer.rides.keys()) this.recheckRide(peer, rideId);
  }

  private drop(peer: EventsPeer, rideId: string) {
    peer.rides.get(rideId)?.unsubscribe();
    peer.rides.delete(rideId);
  }

  private ping() {
    for (const peer of this.peers) {
      if (!peer.alive) { peer.socket.terminate(); continue; }
      peer.alive = false;
      try { peer.socket.ping(); } catch { peer.socket.terminate(); }
    }
  }

  // ---------------------------------------------------------------- shared

  /** The message as an object, or undefined after closing the socket for a malformed one. */
  private parse(peer: WebSocket, data: RawData, binary: boolean): Record<string, unknown> | undefined {
    if (binary) { peer.close(1003, "Text requests are required"); return undefined; }
    let message: unknown;
    try { message = JSON.parse(data.toString()); }
    catch { peer.close(1007, "Invalid request"); return undefined; }
    if (!message || typeof message !== "object" || Array.isArray(message) || !("event" in message)) {
      peer.close(1008, "Unsupported request");
      return undefined;
    }
    return message as Record<string, unknown>;
  }

  private send(peer: WebSocket, event: string, requestId: string, data: Record<string, unknown> = { status: "ok" }) {
    if (peer.readyState === WebSocket.OPEN) {
      peer.send(JSON.stringify({ event, requestId, data }), (error) => { if (error) peer.terminate(); });
    }
  }

  private authStatus(error: unknown): number {
    const status = error instanceof HttpException ? error.getStatus() : 503;
    return status === 401 || status === 403 ? status : 503;
  }

  private reject(request: IncomingMessage, socket: Duplex, status: number) {
    if (socket.destroyed) return;
    const requestId = requestIdFor(request);
    const body = JSON.stringify(httpErrorBody(status, requestId));
    socket.end(`HTTP/1.1 ${status} ${STATUS_CODES[status]}\r\nContent-Type: application/json; charset=utf-8\r\nCache-Control: no-store\r\nX-Request-Id: ${requestId}\r\nContent-Length: ${Buffer.byteLength(body)}\r\nConnection: close\r\n\r\n${body}`, () => socket.destroy());
  }

  async onModuleDestroy() {
    this.stopping = true;
    clearInterval(this.heartbeat);
    clearInterval(this.recheck);
    this.httpServer?.off("upgrade", this.onUpgrade);
    for (const socket of this.pending) socket.destroy();
    if (this.server) {
      for (const peer of this.server.clients) peer.terminate();
      await new Promise<void>((resolve) => this.server!.close(() => resolve()));
    }
  }
}
