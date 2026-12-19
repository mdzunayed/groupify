import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { CommunityAnnouncementsService, announcementTitle, announcementBody } = require("../dist/communities/community-announcements.service.js");
const community = "11111111-1111-4111-8111-111111111111";
const key = "22222222-2222-4222-8222-222222222222";
const stored = { id: "33333333-3333-4333-8333-333333333333", title: "Hilltop Sunrise Ride", body: "Our next ride is on Sunday.\nMeet at 6.",
  createdAt: "2026-12-19T04:00:00.000Z", author: { accountId: "44444444-4444-4444-8444-444444444444", displayName: "Rahim", role: "Leader" } };
const former = { ...stored, id: "55555555-5555-4555-8555-555555555555", author: { ...stored.author, displayName: null, role: null } };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

test("announcement text is tidied and checked like other community text", () => {
  assert.equal(announcementTitle("  Café run "), "Café run");
  assert.equal(announcementTitle("x".repeat(80)), "x".repeat(80));
  assert.equal(announcementBody(" Line one\r\nLine two\rLine three\n\n"), "Line one\nLine two\nLine three");
  assert.equal(announcementBody("😀".repeat(1000)), "😀".repeat(1000));
  for (const value of [undefined, null, 1, "", "   ", "x".repeat(81), "A\nB", "Tab\there", "\u0000"]) {
    assert.throws(() => announcementTitle(value), (error) => error.getStatus() === 400);
  }
  for (const value of [undefined, null, 1, "", " \n ", "x".repeat(1001), "Bell\u0007", "Lone \ud800"]) {
    assert.throws(() => announcementBody(value), (error) => error.getStatus() === 400);
  }
});

test("invalid posts and cursors fail before any SQL", async () => {
  let queries = 0;
  const authorization = { withActiveAccount: async () => { queries += 1; throw new Error("Unexpected account check before validation"); } };
  const { CommunityAuthorizationService } = require("../dist/communities/community-authorization.service.js");
  const value = new CommunityAnnouncementsService(new CommunityAuthorizationService(authorization));
  const base = { requestKey: key, title: "Ride", body: "Sunday" };
  for (const body of [undefined, null, [], {}, { ...base, requestKey: "not-a-key" }, { ...base, requestKey: undefined },
    { title: "Ride", body: "Sunday" }, { ...base, title: "" }, { ...base, body: " " }, { ...base, extra: true }, { ...base, communityId: community }]) {
    await assert.rejects(value.post("fixture", community, body), (error) => error.getStatus() === 400);
  }
  assert.equal(queries, 0);
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const announcements = app.get(CommunityAnnouncementsService);
  announcements.list = async (...args) => { calls.push({ method: "list", args }); return { announcements: [stored, former], nextCursor: former.id }; };
  announcements.post = async (...args) => { calls.push({ method: "post", args }); return stored; };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}

test("announcement responses match the contract with no-store", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  const path = "/v1/communities/{communityId}/announcements";
  const list = await fetch(`${url}/v1/communities/${community}/announcements?after=${key}`, { headers });
  assert.equal(list.status, 200);
  assert.deepEqual(await assertDocumentedResponse(list, path), { announcements: [stored, former], nextCursor: former.id });
  const body = { requestKey: key, title: "Hilltop Sunrise Ride", body: "Our next ride is on Sunday." };
  const posted = await fetch(`${url}/v1/communities/${community}/announcements`, { method: "POST",
    headers: { ...headers, "Content-Type": "application/json; charset=utf-8" }, body: JSON.stringify(body) });
  assert.equal(posted.status, 201);
  assert.deepEqual(await assertDocumentedResponse(posted, path, "post"), stored);
  for (const response of [list, posted]) assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(calls.map((call) => call.method), ["list", "post"]);
  assert.ok(calls.every((call) => call.args[0] === headers.Authorization && call.args[1] === community));
  assert.equal(calls[0].args[2], key);
  assert.deepEqual(calls[1].args[2], body);
});

test("announcement requests refuse unknown or repeated queries and non-JSON posts", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  const base = `${url}/v1/communities/${community}/announcements`;
  for (const response of [await fetch(`${base}?limit=1`, { headers }), await fetch(`${base}?after=${key}&after=${key}`, { headers }),
    await fetch(`${base}?x=1`, { method: "POST", headers: { ...headers, "Content-Type": "application/json" }, body: "{}" })]) {
    assert.equal(response.status, 400);
    await assertSharedErrorResponse(response);
  }
  const text = await fetch(base, { method: "POST", headers: { ...headers, "Content-Type": "text/plain" }, body: "{}" });
  assert.equal(text.status, 415);
  await assertSharedErrorResponse(text);
  assert.deepEqual(calls, []);
});
