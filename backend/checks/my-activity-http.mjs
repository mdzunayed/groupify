import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { MyActivityService } = require("../dist/rides/my-activity.service.js");
const rideId = "11111111-1111-4111-8111-111111111111";
const communityId = "22222222-2222-4222-8222-222222222222";
const announcementId = "33333333-3333-4333-8333-333333333333";
const community = { id: communityId, name: "Mountain Riders", role: "Member" };
const planned = { id: `ride-created-${rideId}`, kind: "ride_created", occurredAt: "2026-12-19T04:00:00.000Z", community,
  ride: { id: rideId, title: "Hilltop Sunrise" }, announcement: null, mine: false };
const announced = { id: `announcement-${announcementId}`, kind: "announcement", occurredAt: "2026-12-19T05:00:00.000Z", community,
  ride: null, announcement: { id: announcementId, title: "Rain plan" }, mine: true };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

test("invalid activity cursors fail before any SQL", async () => {
  let queries = 0;
  const service = new MyActivityService({ withActiveAccount: async (_authorization, operation) =>
    operation({ query: async () => { queries += 1; throw new Error("Unexpected SQL before validation"); } }, { id: "fixture-account" }) });
  for (const after of ["", rideId, `ride-${rideId}`, `ride-joined-${rideId}`, `announcement-${rideId}x`, `x-announcement-${rideId}`, 1, null]) {
    await assert.rejects(service.list("fixture", after), (error) => error.getStatus() === 400);
  }
  assert.equal(queries, 0);
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  app.get(MyActivityService).list = async (...args) => {
    calls.push(args);
    return { activity: [announced, planned], nextCursor: planned.id };
  };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}

test("activity responses match the contract with no-store and pass the cursor on", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  for (const query of ["", `?after=announcement-${announcementId}`]) {
    const response = await fetch(`${url}/v1/me/activity${query}`, { headers });
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("cache-control"), "no-store");
    assert.deepEqual(await assertDocumentedResponse(response, "/v1/me/activity"), { activity: [announced, planned], nextCursor: planned.id });
  }
  assert.deepEqual(calls, [[headers.Authorization, undefined], [headers.Authorization, `announcement-${announcementId}`]]);
});

test("the activity contract refuses unknown fields, unknown kinds and incomplete announcements", async () => {
  const headers = { "Content-Type": "application/json", "X-Request-Id": rideId, "Cache-Control": "no-store" };
  for (const drift of [{ ...planned, extra: true }, { ...planned, kind: "ride_joined" }, { ...announced, announcement: { id: announcementId } }, { ...planned, mine: undefined }]) {
    await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify({ activity: [drift], nextCursor: null }), { headers }), "/v1/me/activity"));
  }
});

test("activity requests refuse other queries and repeated cursors", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  for (const response of [await fetch(`${url}/v1/me/activity?limit=1`, { headers }),
    await fetch(`${url}/v1/me/activity?after=${planned.id}&after=${planned.id}`, { headers }),
    await fetch(`${url}/v1/me/activity?after=${planned.id}&state=new`, { headers })]) {
    assert.equal(response.status, 400);
    await assertSharedErrorResponse(response);
  }
  assert.deepEqual(calls, []);
});
