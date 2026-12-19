import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { CommunityDiscoveryService, discoverSearch, communityVisibility } = require("../dist/communities/community-discovery.service.js");
const community = "11111111-1111-4111-8111-111111111111";
const cursor = "22222222-2222-4222-8222-222222222222";
const found = { id: community, name: "Dhaka Night Riders", description: "Friday rides.", memberCount: 12 };
const joined = { id: community, name: "Dhaka Night Riders", role: "Member", memberCount: 13, description: null, visibility: "public" };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

test("a Discover search is tidied like a community name and empty means no search", () => {
  assert.equal(discoverSearch(undefined), null);
  assert.equal(discoverSearch("   "), null);
  assert.equal(discoverSearch("  Café "), "Café");
  assert.equal(discoverSearch("x".repeat(100)), "x".repeat(100));
  for (const value of [null, 1, [], "x".repeat(101), "A\nB", "Tab\there", "Lone \ud800"]) {
    assert.throws(() => discoverSearch(value), (error) => error.getStatus() === 400);
  }
  assert.equal(communityVisibility("public"), "public");
  assert.equal(communityVisibility("private"), "private");
  for (const value of [undefined, null, "", "Public", "open", true]) assert.throws(() => communityVisibility(value), (error) => error.getStatus() === 400);
});

test("bad searches, cursors, ids and visibilities fail before any SQL", async () => {
  let queries = 0;
  const accounts = { withActiveAccount: async () => { queries += 1; throw new Error("Unexpected account check before validation"); } };
  const { CommunityAuthorizationService } = require("../dist/communities/community-authorization.service.js");
  const value = new CommunityDiscoveryService(accounts, new CommunityAuthorizationService(accounts));
  for (const [search, after] of [["A\nB", undefined], ["x".repeat(101), undefined], [undefined, "not-a-cursor"], [undefined, `${cursor}x`]]) {
    await assert.rejects(value.discover("fixture", search, after), (error) => error.getStatus() === 400);
  }
  for (const id of [undefined, "", "not-a-uuid", `${community}x`]) await assert.rejects(value.join("fixture", id), (error) => error.getStatus() === 400);
  for (const visibility of [undefined, "open", "PUBLIC"]) {
    await assert.rejects(value.setVisibility("fixture", community, visibility), (error) => error.getStatus() === 400);
  }
  assert.equal(queries, 0);
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const discovery = app.get(CommunityDiscoveryService);
  discovery.discover = async (...args) => { calls.push({ method: "discover", args }); return { communities: [{ ...found, hidden: "x" }], nextCursor: cursor }; };
  discovery.join = async (...args) => { calls.push({ method: "join", args }); return { ...joined, privateFixtureMarker: "hidden" }; };
  discovery.setVisibility = async (...args) => { calls.push({ method: "setVisibility", args }); return { id: community, visibility: "public" }; };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}
const headers = { Authorization: "Bearer fixture-only-marker" };
const json = { ...headers, "Content-Type": "application/json; charset=utf-8" };

test("Discover, join and visibility responses match the contract with no-store", async () => {
  const { url, calls } = await start();
  const list = await fetch(`${url}/v1/discover/communities?q=${encodeURIComponent("Night ")}&after=${cursor}`, { headers });
  assert.equal(list.status, 200);
  assert.deepEqual(await assertDocumentedResponse(list, "/v1/discover/communities"), { communities: [found], nextCursor: cursor });
  const plain = await fetch(`${url}/v1/discover/communities`, { headers });
  assert.equal(plain.status, 200);
  await assertDocumentedResponse(plain, "/v1/discover/communities");
  const join = await fetch(`${url}/v1/communities/${community}/join`, { method: "POST", headers });
  assert.equal(join.status, 200);
  assert.deepEqual(await assertDocumentedResponse(join, "/v1/communities/{communityId}/join", "post"), joined);
  const joinEmpty = await fetch(`${url}/v1/communities/${community}/join`, { method: "POST", headers: json, body: "{}" });
  assert.equal(joinEmpty.status, 200);
  await assertDocumentedResponse(joinEmpty, "/v1/communities/{communityId}/join", "post");
  const visibility = await fetch(`${url}/v1/communities/${community}/visibility`, { method: "PUT", headers: json, body: JSON.stringify({ visibility: "public" }) });
  assert.equal(visibility.status, 200);
  assert.deepEqual(await assertDocumentedResponse(visibility, "/v1/communities/{communityId}/visibility", "put"), { id: community, visibility: "public" });
  for (const response of [list, plain, join, joinEmpty, visibility]) assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(calls.map((call) => call.method), ["discover", "discover", "join", "join", "setVisibility"]);
  assert.ok(calls.every((call) => call.args[0] === headers.Authorization));
  assert.deepEqual(calls[0].args.slice(1), ["Night ", cursor]);
  assert.deepEqual(calls[1].args.slice(1), [undefined, undefined]);
  assert.equal(calls[2].args[1], community);
  assert.deepEqual(calls[4].args.slice(1), [community, "public"]);
});

test("unknown or repeated queries, bodies on reads, input on joins and loose visibility bodies are refused", async () => {
  const { url, calls } = await start();
  const discover = `${url}/v1/discover/communities`;
  const join = `${url}/v1/communities/${community}/join`;
  const visibility = `${url}/v1/communities/${community}/visibility`;
  const refused = [
    await fetch(`${discover}?limit=1`, { headers }),
    await fetch(`${discover}?q=a&q=b`, { headers }),
    await fetch(`${discover}?after=${cursor}&after=${cursor}`, { headers }),
    await fetch(`${join}?x=1`, { method: "POST", headers }),
    await fetch(join, { method: "POST", headers: json, body: JSON.stringify({ role: "Leader" }) }),
    await fetch(join, { method: "POST", headers: json, body: "[]" }),
    await fetch(`${visibility}?x=1`, { method: "PUT", headers: json, body: JSON.stringify({ visibility: "public" }) }),
    await fetch(visibility, { method: "PUT", headers: json, body: "{}" }),
    await fetch(visibility, { method: "PUT", headers: json, body: JSON.stringify({ visibility: "public", name: "x" }) }),
  ];
  for (const response of refused) { assert.equal(response.status, 400); await assertSharedErrorResponse(response); }
  for (const response of [
    await fetch(join, { method: "POST", headers: { ...headers, "Content-Type": "text/plain" }, body: "join" }),
    await fetch(visibility, { method: "PUT", headers: { ...headers, "Content-Type": "text/plain" }, body: "public" }),
  ]) { assert.equal(response.status, 415); await assertSharedErrorResponse(response); }
  assert.equal(calls.length, 0);
});

test("Discover adds no community lookup route", async () => {
  const { url, calls } = await start();
  for (const [method, suffix] of [["GET", `/v1/communities/${community}`], ["GET", "/v1/communities/discover"],
    ["DELETE", `/v1/communities/${community}/join`], ["GET", `/v1/discover/communities/${community}`]]) {
    const response = await fetch(`${url}${suffix}`, { method, headers });
    assert.equal(response.status, 404); await assertSharedErrorResponse(response);
  }
  assert.equal(calls.length, 0);
});
