import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const invites = require("../dist/communities/community-invites.service.js");
const { CommunityInvitesService, typedInviteCode, newInviteCode, inviteAlphabet, inviteAttemptLimit, inviteAttemptWindowMs } = invites;
const communityId = "11111111-1111-4111-8111-111111111111";
const invite = { code: "7K4QM2XP", expiresAt: "2026-12-31T04:00:00.000Z" };
const joined = { id: communityId, name: "Sunday Riders", role: "Member", alreadyMember: false };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

test("typed codes ignore case, spaces and dashes; anything else is not a code", () => {
  assert.equal(typedInviteCode("7k4q-m2xp"), "7K4QM2XP");
  assert.equal(typedInviteCode(" 7K4Q M2XP "), "7K4QM2XP");
  for (const text of ["", "7K4QM2X", "7K4QM2XPA", "7K4QM2X0", "OK4QM2XP", "1K4QM2XP", "IK4QM2XP", "7K4QM2X!"]) assert.equal(typedInviteCode(text), null);
  for (const value of [undefined, null, 1, {}, [], "x".repeat(33)]) assert.throws(() => typedInviteCode(value), (error) => error.getStatus() === 400);
});

test("new codes are eight characters from the readable alphabet", () => {
  assert.equal(inviteAlphabet.length, 32);
  for (const character of "01OI") assert.ok(!inviteAlphabet.includes(character));
  assert.equal(newInviteCode(() => 0), "22222222");
  assert.equal(newInviteCode(() => 31), "ZZZZZZZZ");
  for (let i = 0; i < 50; i += 1) assert.match(newInviteCode(), /^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$/);
});

function joinService(rows = () => []) {
  const queries = [];
  const service = new CommunityInvitesService({ withActiveAccount: async (_authorization, operation) =>
    operation({ query: async (sql, values) => { queries.push(sql); return { rows: rows(sql, values) }; } }, { id: "fixture-account" }) }, {});
  return { service, queries };
}

test("a malformed join fails before any SQL, and text that cannot be a code is a failed attempt without a lookup", async () => {
  const { service, queries } = joinService();
  for (const value of [undefined, 7, "x".repeat(33)]) await assert.rejects(service.join("fixture", value), (error) => error.getStatus() === 400);
  assert.equal(queries.length, 0);
  await assert.rejects(service.join("fixture", "not a code"), (error) => error.getStatus() === 404);
  assert.equal(queries.length, 0);
});

test("ten failed codes in fifteen minutes ask the account to wait; the window then starts again", async () => {
  const { service } = joinService();
  let now = 1_000_000;
  service.now = () => now;
  for (let i = 0; i < inviteAttemptLimit; i += 1) await assert.rejects(service.join("fixture", "22222222"), (error) => error.getStatus() === 404);
  await assert.rejects(service.join("fixture", "22222222"), (error) => error.getStatus() === 429);
  now += inviteAttemptWindowMs;
  await assert.rejects(service.join("fixture", "22222222"), (error) => error.getStatus() === 404);
});

test("a live code adds a Member; a rider already in the community keeps their role", async () => {
  const fresh = joinService((sql) => sql.includes("FROM community_invites") ? [{ community_id: communityId, name: "Sunday Riders" }]
    : sql.includes("INSERT INTO community_memberships") ? [{ role: "Member" }] : []);
  assert.deepEqual(await fresh.service.join("fixture", "7k4q-m2xp"), joined);
  const again = joinService((sql) => sql.includes("FROM community_invites") ? [{ community_id: communityId, name: "Sunday Riders" }]
    : sql.includes("SELECT role") ? [{ role: "Co-leader" }] : []);
  assert.deepEqual(await again.service.join("fixture", "7K4QM2XP"), { ...joined, role: "Co-leader", alreadyMember: true });
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const service = app.get(CommunityInvitesService);
  let live = invite;
  service.current = async (...args) => { calls.push({ method: "current", args }); return live; };
  service.create = async (...args) => { calls.push({ method: "create", args }); return invite; };
  service.revoke = async (...args) => { calls.push({ method: "revoke", args }); live = null; };
  service.join = async (...args) => { calls.push({ method: "join", args }); return joined; };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}

test("invite responses match the contract with no-store", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  const path = "/v1/communities/{communityId}/invite";
  const read = await fetch(`${url}/v1/communities/${communityId}/invite`, { headers });
  assert.equal(read.status, 200);
  assert.deepEqual(await assertDocumentedResponse(read, path), { invite });
  const made = await fetch(`${url}/v1/communities/${communityId}/invite`, { method: "POST", headers });
  assert.equal(made.status, 201);
  assert.deepEqual(await assertDocumentedResponse(made, path, "post"), invite);
  const off = await fetch(`${url}/v1/communities/${communityId}/invite`, { method: "DELETE", headers });
  assert.equal(off.status, 204);
  await assertDocumentedResponse(off, path, "delete");
  const none = await fetch(`${url}/v1/communities/${communityId}/invite`, { headers });
  assert.deepEqual(await assertDocumentedResponse(none, path), { invite: null });
  const join = await fetch(`${url}/v1/invites/join`, { method: "POST", headers: { ...headers, "Content-Type": "application/json" },
    body: JSON.stringify({ code: "7k4q-m2xp" }) });
  assert.equal(join.status, 200);
  assert.deepEqual(await assertDocumentedResponse(join, "/v1/invites/join", "post"), joined);
  for (const response of [read, made, off, none, join]) assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(calls.map((call) => call.method), ["current", "create", "revoke", "current", "join"]);
  assert.ok(calls.every((call) => call.args[0] === headers.Authorization));
  assert.ok(calls.slice(0, 4).every((call) => call.args[1] === communityId));
  assert.equal(calls[4].args[1], "7k4q-m2xp");
});

test("invite requests refuse queries, bodies on code requests, other join fields and non-JSON joins", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  const json = { ...headers, "Content-Type": "application/json" };
  for (const response of [
    await fetch(`${url}/v1/communities/${communityId}/invite?x=1`, { headers }),
    await fetch(`${url}/v1/communities/${communityId}/invite`, { method: "POST", headers: json, body: "{}" }),
    await fetch(`${url}/v1/communities/${communityId}/invite`, { method: "DELETE", headers: json, body: "{}" }),
    await fetch(`${url}/v1/invites/join?x=1`, { method: "POST", headers: json, body: JSON.stringify({ code: "7K4QM2XP" }) }),
    await fetch(`${url}/v1/invites/join`, { method: "POST", headers: json, body: JSON.stringify({ code: "7K4QM2XP", role: "Leader" }) }),
    await fetch(`${url}/v1/invites/join`, { method: "POST", headers: json, body: JSON.stringify(["7K4QM2XP"]) }),
  ]) {
    assert.equal(response.status, 400);
    await assertSharedErrorResponse(response);
  }
  const text = await fetch(`${url}/v1/invites/join`, { method: "POST", headers: { ...headers, "Content-Type": "text/plain" }, body: "7K4QM2XP" });
  assert.equal(text.status, 415);
  await assertSharedErrorResponse(text);
  assert.equal(calls.length, 0);
});
