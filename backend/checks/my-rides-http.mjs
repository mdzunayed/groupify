import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { MyRidesService } = require("../dist/rides/my-rides.service.js");
const rideId = "11111111-1111-4111-8111-111111111111";
const communityId = "22222222-2222-4222-8222-222222222222";
const ride = { id: rideId, communityId, mode: "scheduled", scheduledFor: "2030-01-26T07:00:00.000Z", title: "Sunday Hills Ride",
  vehicleType: "motorcycle", state: "draft", createdAt: "2026-12-15T04:00:00.000Z", startedAt: null, endedAt: null, joined: false,
  going: true, participantCount: 3 };
const finished = { ...ride, state: "completed", startedAt: "2026-12-15T05:00:00.000Z", endedAt: "2026-12-15T07:00:00.000Z", going: false };
const community = { id: communityId, name: "Mountain Riders", role: "Member" };
const statistics = { completedRides: 1, totalDurationSeconds: 7200, latestRideAt: finished.endedAt, measuredRides: 1, totalDistanceMeters: 42300 };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

test("invalid ride cursors fail before any SQL", async () => {
  let queries = 0;
  const service = new MyRidesService({ withActiveAccount: async (_authorization, operation) =>
    operation({ query: async () => { queries += 1; throw new Error("Unexpected SQL before validation"); } }, { id: "fixture-account" }) });
  for (const after of ["", "not-a-ride", `${rideId}x`, 1, null]) {
    await assert.rejects(service.upcoming("fixture", after), (error) => error.getStatus() === 400);
    await assert.rejects(service.history("fixture", after), (error) => error.getStatus() === 400);
  }
  assert.equal(queries, 0);
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const rides = app.get(MyRidesService);
  rides.upcoming = async (...args) => { calls.push({ method: "upcoming", args }); return { rides: [{ ride, community }], nextCursor: rideId }; };
  rides.history = async (...args) => {
    calls.push({ method: "history", args });
    return { rides: [{ ride: finished, community, durationSeconds: 7200, destination: { latitude: 23.9, longitude: 90.5 }, breakpointCount: 1,
      distanceMeters: 42300 }], nextCursor: null };
  };
  rides.statistics = async (...args) => { calls.push({ method: "statistics", args }); return statistics; };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}

test("my ride responses match the contract with no-store and pass the cursor on", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  const upcoming = await fetch(`${url}/v1/me/rides?after=${rideId}`, { headers });
  assert.equal(upcoming.status, 200);
  assert.deepEqual(await assertDocumentedResponse(upcoming, "/v1/me/rides"), { rides: [{ ride, community }], nextCursor: rideId });
  const history = await fetch(`${url}/v1/me/rides/history`, { headers });
  assert.equal(history.status, 200);
  assert.deepEqual(await assertDocumentedResponse(history, "/v1/me/rides/history"), { rides: [{ ride: finished, community,
    durationSeconds: 7200, destination: { latitude: 23.9, longitude: 90.5, name: null }, breakpointCount: 1, distanceMeters: 42300 }],
    nextCursor: null });
  const stats = await fetch(`${url}/v1/me/rides/history/stats`, { headers });
  assert.equal(stats.status, 200);
  assert.deepEqual(await assertDocumentedResponse(stats, "/v1/me/rides/history/stats"), statistics);
  for (const response of [upcoming, history, stats]) assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(calls.map((call) => call.method), ["upcoming", "history", "statistics"]);
  assert.ok(calls.every((call) => call.args[0] === headers.Authorization));
  assert.equal(calls[0].args[1], rideId);
  assert.equal(calls[1].args[1], undefined);
});

test("my ride requests refuse other queries, repeated cursors and bodies", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  for (const response of [await fetch(`${url}/v1/me/rides?limit=1`, { headers }),
    await fetch(`${url}/v1/me/rides?after=${rideId}&after=${rideId}`, { headers }),
    await fetch(`${url}/v1/me/rides/history?state=completed`, { headers }),
    await fetch(`${url}/v1/me/rides/history/stats?after=${rideId}`, { headers }),
    await fetch(`${url}/v1/me/rides/history/stats?`, { headers })]) {
    assert.equal(response.status, 400);
    await assertSharedErrorResponse(response);
  }
  assert.deepEqual(calls, []);
});
