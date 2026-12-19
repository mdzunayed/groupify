import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { CommunityMembershipChangesService, newInvitationCode, invitationCode } =
  require("../dist/communities/community-membership-changes.service.js");
const community = "11111111-1111-4111-8111-111111111111";
const member = "22222222-2222-4222-8222-222222222222";
const code = "7KQ2-M9XD-4TRB-H3WP";
const expiresAt = new Date("2026-12-26T10:00:00.000Z");
const joined = { id: community, name: "Dhaka Night Riders", role: "Member", memberCount: 13, description: null, visibility: "private" };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

test("invite codes are 16 Crockford base32 characters and are read as riders type them", () => {
  assert.equal(newInvitationCode(Buffer.alloc(10)), "0000-0000-0000-0000");
  assert.equal(newInvitationCode(Buffer.alloc(10, 0xff)), "ZZZZ-ZZZZ-ZZZZ-ZZZZ");
  for (let i = 0; i < 50; i++) assert.match(newInvitationCode(), /^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){3}$/);
  assert.equal(invitationCode(code), "7KQ2M9XD4TRBH3WP");
  assert.equal(invitationCode(" 7kq2 m9xd-4trb h3wp "), "7KQ2M9XD4TRBH3WP");
  // O, I and L read as 0, 1 and 1.
  assert.equal(invitationCode("OOOO-IIII-LLLL-0000"), "0000111111110000");
  for (const value of [undefined, null, 1, "", "7KQ2-M9XD-4TRB", "7KQ2-M9XD-4TRB-H3WPX", "UUUU-UUUU-UUUU-UUUU", "7KQ2-M9XD-4TRB-H3W!", "x".repeat(65)]) {
    assert.throws(() => invitationCode(value), (error) => error.getStatus() === 400);
  }
});

test("bad ids and codes fail before any SQL", async () => {
  let queries = 0;
  const accounts = { withActiveAccount: async () => { queries += 1; throw new Error("Unexpected account check before validation"); } };
  const { CommunityAuthorizationService } = require("../dist/communities/community-authorization.service.js");
  const value = new CommunityMembershipChangesService(accounts, new CommunityAuthorizationService(accounts));
  for (const id of [undefined, "", "not-a-uuid", `${member}x`]) await assert.rejects(value.remove("fixture", community, id), (error) => error.getStatus() === 400);
  for (const bad of [undefined, "short", "UUUU-UUUU-UUUU-UUUU"]) {
    await assert.rejects(value.preview("fixture", bad), (error) => error.getStatus() === 400);
    await assert.rejects(value.accept("fixture", bad), (error) => error.getStatus() === 400);
  }
  assert.equal(queries, 0);
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const changes = app.get(CommunityMembershipChangesService);
  changes.leave = async (...args) => { calls.push({ method: "leave", args }); };
  changes.remove = async (...args) => { calls.push({ method: "remove", args }); };
  changes.invite = async (...args) => { calls.push({ method: "invite", args }); return { code, expiresAt, hidden: "x" }; };
  changes.preview = async (...args) => {
    calls.push({ method: "preview", args });
    return { communityId: community, name: "Dhaka Night Riders", description: "Friday rides.", memberCount: 12, expiresAt, joined: false, hidden: "x" };
  };
  changes.accept = async (...args) => { calls.push({ method: "accept", args }); return { ...joined, hidden: "x" }; };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}
const headers = { Authorization: "Bearer fixture-only-marker" };
const json = { ...headers, "Content-Type": "application/json; charset=utf-8" };

test("leave, remove, invite, preview and accept match the contract with no-store", async () => {
  const { url, calls } = await start();
  const leave = await fetch(`${url}/v1/communities/${community}/leave`, { method: "POST", headers });
  assert.equal(leave.status, 204);
  await assertDocumentedResponse(leave, "/v1/communities/{communityId}/leave", "post");
  const remove = await fetch(`${url}/v1/communities/${community}/members/${member}`, { method: "DELETE", headers });
  assert.equal(remove.status, 204);
  await assertDocumentedResponse(remove, "/v1/communities/{communityId}/members/{accountId}", "delete");
  const invite = await fetch(`${url}/v1/communities/${community}/invitations`, { method: "POST", headers: json, body: "{}" });
  assert.equal(invite.status, 201);
  assert.deepEqual(await assertDocumentedResponse(invite, "/v1/communities/{communityId}/invitations", "post"),
    { code, expiresAt: expiresAt.toISOString() });
  const preview = await fetch(`${url}/v1/invitations/${encodeURIComponent("7kq2 m9xd 4trb h3wp")}`, { headers });
  assert.equal(preview.status, 200);
  assert.deepEqual(await assertDocumentedResponse(preview, "/v1/invitations/{code}"), { communityId: community, name: "Dhaka Night Riders",
    description: "Friday rides.", memberCount: 12, expiresAt: expiresAt.toISOString(), joined: false });
  const accept = await fetch(`${url}/v1/invitations/${code}/accept`, { method: "POST", headers });
  assert.equal(accept.status, 200);
  assert.deepEqual(await assertDocumentedResponse(accept, "/v1/invitations/{code}/accept", "post"), joined);
  for (const response of [leave, remove, invite, preview, accept]) assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(calls.map((call) => call.method), ["leave", "remove", "invite", "preview", "accept"]);
  assert.ok(calls.every((call) => call.args[0] === headers.Authorization));
  assert.deepEqual(calls[1].args.slice(1), [community, member]);
  assert.equal(calls[3].args[1], "7kq2 m9xd 4trb h3wp");
});

test("queries and input on these commands are refused before the service", async () => {
  const { url, calls } = await start();
  const refused = [
    await fetch(`${url}/v1/communities/${community}/leave?x=1`, { method: "POST", headers }),
    await fetch(`${url}/v1/communities/${community}/leave`, { method: "POST", headers: json, body: JSON.stringify({ role: "Member" }) }),
    await fetch(`${url}/v1/communities/${community}/members/${member}`, { method: "DELETE", headers: json, body: "[]" }),
    await fetch(`${url}/v1/communities/${community}/invitations`, { method: "POST", headers: json, body: JSON.stringify({ days: 30 }) }),
    await fetch(`${url}/v1/invitations/${code}?x=1`, { headers }),
    await fetch(`${url}/v1/invitations/${code}/accept`, { method: "POST", headers: json, body: JSON.stringify({ role: "Leader" }) }),
  ];
  for (const response of refused) { assert.equal(response.status, 400); await assertSharedErrorResponse(response); }
  const plain = await fetch(`${url}/v1/communities/${community}/leave`, { method: "POST", headers: { ...headers, "Content-Type": "text/plain" }, body: "go" });
  assert.equal(plain.status, 415);
  await assertSharedErrorResponse(plain);
  assert.equal(calls.length, 0);
});
