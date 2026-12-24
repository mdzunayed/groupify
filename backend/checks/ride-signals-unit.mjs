import assert from "node:assert/strict";
import { afterEach, beforeEach, mock, test } from "node:test";
import { createRequire } from "node:module";
import { setTimeout as delay } from "node:timers/promises";
import { ForbiddenException, UnauthorizedException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import { connect, nextFrame, terminate, within } from "./realtime-client.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { AccountAuthorizationService } = require("../dist/accounts/account-authorization.service.js");
const { ActiveRideAuthorizationService } = require("../dist/rides/active-ride-authorization.service.js");
const { RideSignalsService } = require("../dist/realtime/ride-signals.service.js");
const { realtimeLimits } = require("../dist/realtime/realtime-gateway.service.js");

const communityId = "11111111-1111-4111-8111-111111111111";
const rideId = "22222222-2222-4222-8222-222222222222";
const otherRide = "33333333-3333-4333-8333-333333333333";
let app, baseUrl, clients, previous, output, participant, signals, participantChecks;

beforeEach(() => {
  previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED,
    GROUPIFY_WS_ENABLED: process.env.GROUPIFY_WS_ENABLED };
  clients = new Set(); output = []; participant = () => undefined; participantChecks = 0;
  for (const method of ["log", "warn", "error"]) mock.method(console, method, (...args) => { output.push(args); });
});
afterEach(async () => {
  await terminate(clients);
  await app?.close(); app = undefined;
  for (const [key, value] of Object.entries(previous)) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
  const count = output.length;
  mock.restoreAll();
  assert.equal(count, 0, "No socket or request data may reach console output");
});

async function start({ enabled } = {}) {
  process.env.NODE_ENV = "test";
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  if (enabled === undefined) delete process.env.GROUPIFY_WS_ENABLED; else process.env.GROUPIFY_WS_ENABLED = enabled;
  app = await NestFactory.create(AppModule, { logger: false });
  const account = (authorization) => {
    if (authorization === "Bearer fixture-only-marker") return { id: "fixture-account" };
    if (authorization === "Bearer second-fixture") return { id: "second-account" };
    throw new UnauthorizedException();
  };
  app.get(AccountAuthorizationService).withActiveAccount = async (authorization, operation) => operation(undefined, account(authorization));
  app.get(ActiveRideAuthorizationService).withParticipant = async (authorization, community, ride, operation) => {
    participantChecks += 1;
    account(authorization);
    participant(ride);
    return operation(undefined, { accountId: "fixture-account", communityId: community, rideId: ride, role: "Member" });
  };
  signals = app.get(RideSignalsService);
  await app.listen(0, "127.0.0.1");
  baseUrl = await app.getUrl();
}
function client(options = {}) {
  const value = connect(baseUrl, { path: "/v1/events", ...options });
  clients.add(value);
  return value;
}
async function opened(options) {
  const value = client(options);
  await within(value.opened);
  assert.equal((await within(value.initial)).event, "connected");
  return value;
}
async function request(value, message) {
  const frame = nextFrame(value.peer);
  value.peer.send(JSON.stringify(message));
  return within(frame);
}
const subscribe = (value, ride = rideId) => request(value, { event: "subscribe", communityId, rideId: ride });

test("a participant subscribes and receives only hints, never ride data", async () => {
  await start();
  const value = await opened();
  const answer = await subscribe(value, rideId.toUpperCase());
  assert.equal(answer.event, "subscribed");
  assert.deepEqual(answer.data, { rideId });
  assert.deepEqual(Object.keys(answer).sort(), ["data", "event", "requestId"]);
  assert.equal(signals.listenerCount(rideId), 1);

  const hint = nextFrame(value.peer);
  signals.emit(rideId, "speaker");
  signals.emit(rideId, "chat");
  signals.emit(otherRide, "chat");
  const frame = await within(hint);
  assert.equal(frame.event, "ride_changed");
  // Writes in one turn of the event loop arrive as one hint, topics in a fixed order.
  assert.deepEqual(frame.data, { rideId, topics: ["chat", "speaker"] });
});

test("a rider who does not take part gets the read's status and no subscription", async () => {
  await start();
  const value = await opened();
  participant = () => { throw new ForbiddenException("private-fixture-marker"); };
  const answer = await subscribe(value);
  assert.equal(answer.event, "subscribe_failed");
  assert.deepEqual(answer.data, { rideId, status: 403 });
  assert.ok(!JSON.stringify(answer).includes("private-fixture-marker"));
  assert.equal(signals.listenerCount(rideId), 0);
  assert.equal(value.peer.readyState, 1);
});

test("unsubscribing and closing remove the listener", async () => {
  await start();
  const value = await opened();
  await subscribe(value);
  const answer = await request(value, { event: "unsubscribe", rideId });
  assert.deepEqual([answer.event, answer.data], ["unsubscribed", { rideId }]);
  assert.equal(signals.listenerCount(rideId), 0);
  await subscribe(value);
  assert.equal(signals.listenerCount(rideId), 1);
  value.peer.close();
  await within(value.closed);
  await delay(50);
  assert.equal(signals.listenerCount(rideId), 0);
});

test("a socket follows at most four rides and an account opens at most five sockets", async () => {
  await start();
  const value = await opened();
  const rides = Array.from({ length: realtimeLimits.ridesPerSocket + 1 }, (_, index) => `44444444-4444-4444-8444-${String(index).padStart(12, "0")}`);
  for (const ride of rides.slice(0, -1)) assert.equal((await subscribe(value, ride)).event, "subscribed");
  assert.deepEqual((await subscribe(value, rides.at(-1))).data, { rideId: rides.at(-1), status: 429 });
  // Subscribing again to a followed ride is not a new ride.
  assert.equal((await subscribe(value, rides[0])).event, "subscribed");

  for (let index = 1; index < realtimeLimits.socketsPerAccount; index += 1) await opened();
  assert.equal((await within(client().rejected)).status, 429);
  await opened({ authorization: "Bearer second-fixture" });
});

test("a ride change rechecks participation and drops a rider who left", async () => {
  await start();
  const value = await opened();
  await subscribe(value);
  participant = () => { throw new ForbiddenException(); };
  const frames = [];
  const both = new Promise((resolve) => value.peer.on("message", (data) => {
    frames.push(JSON.parse(data.toString()));
    if (frames.length === 2) resolve();
  }));
  signals.emit(rideId, "ride");
  await within(both);
  assert.deepEqual([frames[0].event, frames[0].data], ["ride_changed", { rideId, topics: ["ride"] }]);
  assert.deepEqual([frames[1].event, frames[1].data], ["unsubscribed", { rideId, status: 403 }]);
  assert.equal(signals.listenerCount(rideId), 0);
});

test("a session that ends closes the socket", async () => {
  await start();
  const value = await opened();
  await subscribe(value);
  app.get(ActiveRideAuthorizationService).withParticipant = async () => { throw new UnauthorizedException(); };
  value.peer.send(JSON.stringify({ event: "subscribe", communityId, rideId: otherRide }));
  assert.equal((await within(value.closed)).code, 1008);
});

test("malformed, binary and unknown requests close the socket before any ride check", async () => {
  await start();
  for (const [payload, code] of [["{private", 1007], [Buffer.from("x"), 1003],
    [JSON.stringify({ event: "subscribe", communityId, rideId: "not-a-ride" }), 1008],
    [JSON.stringify({ event: "subscribe", communityId, rideId, extra: true }), 1008],
    [JSON.stringify({ event: "check_account" }), 1008], ["x".repeat(8193), 1009]]) {
    const value = await opened();
    const before = participantChecks;
    value.peer.send(payload);
    assert.equal((await within(value.closed)).code, code);
    assert.equal(participantChecks, before);
  }
});

test("upgrades need the bearer header and the exact path, and the socket can be switched off", async () => {
  await start();
  for (const options of [{ authorization: undefined }, { path: "/v1/events?token=private" }, { path: "/v1/development/events" },
    { headers: { "Sec-WebSocket-Protocol": "private" } }]) {
    assert.ok([400, 401, 404].includes((await within(client(options).rejected)).status));
  }
  await app.close(); app = undefined;
  await start({ enabled: "false" });
  const value = client();
  await within(value.closed);
  assert.equal(value.peer.readyState, 3);
});

test("location hints keep a five second gap per ride; other topics are immediate", async () => {
  let now = 1_000_000;
  const service = new RideSignalsService(() => now);
  const seen = [];
  service.subscribe(rideId, (_ride, topics) => seen.push(topics));
  service.emit(rideId, "locations");
  await delay(5);
  service.emit(rideId, "locations");
  service.emit(rideId, "chat");
  await delay(5);
  assert.deepEqual(seen, [["locations"], ["chat"]]);
  now += 5000;
  await delay(5100);
  assert.deepEqual(seen, [["locations"], ["chat"], ["locations"]]);
  service.onModuleDestroy();
  service.emit(rideId, "chat");
  await delay(5);
  assert.equal(seen.length, 3);
});
