import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { request as httpRequest } from "node:http";
import { HttpException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import { assertDocumentedResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { SpeakerSlotService } = require("../dist/ptt/speaker-slot.service.js");
const communityId = "11111111-1111-4111-8111-111111111111";
const rideId = "22222222-2222-4222-8222-222222222222";
const accountId = "33333333-3333-4333-8333-333333333333";
const sessionId = "44444444-4444-4444-8444-444444444444";
const instant = "2099-01-01T00:00:00.000Z";
const path = "/v1/communities/{communityId}/rides/{rideId}/speaker";
const base = `/v1/communities/${communityId}/rides/${rideId}/speaker`;
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_AUTH_ENABLED: process.env.GROUPIFY_DEV_AUTH_ENABLED, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app;
afterEach(async () => {
  await app?.close(); app = undefined;
  for (const [key, value] of Object.entries(previous)) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
});
async function start(stub = true) {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const state = { current: { rideId, speaker: null } };
  if (stub) {
    const service = app.get(SpeakerSlotService);
    service.current = async (...args) => { calls.push(["current", ...args]); return state.current; };
    service.claim = async (...args) => {
      calls.push(["claim", ...args]);
      return { rideId, communityId, speakerAccountId: accountId, speakerRole: "Member", sessionId: args[3], fence: "7", claimedAt: instant };
    };
    service.release = async (...args) => { calls.push(["release", ...args]); return { released: args[4] === "7" }; };
  }
  await app.listen(0, "127.0.0.1"); return { url: await app.getUrl(), calls, state };
}
function send(url, action, body, extra = {}) {
  return fetch(`${url}${base}${action === "current" ? "" : `/${action}`}${extra.query ?? ""}`, {
    method: action === "current" ? "GET" : "POST",
    headers: { Authorization: "Bearer fixture-only-marker", ...(body === undefined && !extra.raw ? {} : { "Content-Type": "application/json" }), ...extra.headers },
    ...(body === undefined && !extra.raw ? {} : { body: extra.raw ?? JSON.stringify(body) }),
  });
}
// Fetch refuses a GET body, so this sends one directly.
function getWithBody(url, body) {
  return new Promise((resolve, reject) => {
    const outgoing = httpRequest(`${url}${base}`, { method: "GET", headers: { Authorization: "Bearer fixture-only-marker",
      "Content-Type": "application/json", "Content-Length": Buffer.byteLength(body) } }, (incoming) => {
      const chunks = [];
      incoming.on("data", (chunk) => chunks.push(chunk));
      incoming.on("error", reject);
      incoming.on("end", () => {
        const headers = new Headers();
        for (let index = 0; index < incoming.rawHeaders.length; index += 2) headers.append(incoming.rawHeaders[index], incoming.rawHeaders[index + 1]);
        resolve(new Response(Buffer.concat(chunks), { status: incoming.statusCode, headers }));
      });
    });
    outgoing.on("error", reject);
    outgoing.end(body);
  });
}
const contract = (action) => (action === "current" ? path : `${path}/${action}`);
const method = (action) => (action === "current" ? "get" : "post");

test("speaker HTTP reads, claims and releases through the slot service with no-store responses", async () => {
  const { url, calls, state } = await start();
  let response = await send(url, "current");
  assert.equal(response.status, 200); assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(await assertDocumentedResponse(response, path), { rideId, speaker: null });
  assert.deepEqual(calls.at(-1), ["current", "Bearer fixture-only-marker", communityId, rideId]);

  state.current = { rideId, speaker: { accountId, role: "Leader", claimedAt: instant, control: null } };
  response = await send(url, "current");
  assert.deepEqual((await assertDocumentedResponse(response, path)).speaker.control, null);
  state.current = { rideId, speaker: { accountId, role: "Member", claimedAt: instant, control: { sessionId, fence: "7" } } };
  response = await send(url, "current");
  assert.deepEqual((await assertDocumentedResponse(response, path)).speaker.control, { sessionId, fence: "7" });

  response = await send(url, "claim", { sessionId });
  assert.equal(response.status, 200); assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(await assertDocumentedResponse(response, contract("claim"), "post"),
    { rideId, speaker: { accountId, role: "Member", claimedAt: instant, control: { sessionId, fence: "7" } } });
  assert.deepEqual(calls.at(-1), ["claim", "Bearer fixture-only-marker", communityId, rideId, sessionId]);

  for (const [fence, released] of [["7", true], ["6", false]]) {
    response = await send(url, "release", { fence, sessionId });
    assert.equal(response.status, 200); assert.equal(response.headers.get("cache-control"), "no-store");
    assert.deepEqual(await assertDocumentedResponse(response, contract("release"), "post"), { released });
    assert.deepEqual(calls.at(-1), ["release", "Bearer fixture-only-marker", communityId, rideId, sessionId, fence]);
  }
});

test("speaker HTTP refuses selectors, bodies on reads, other media types and extra or missing fields", async () => {
  const { url, calls } = await start();
  for (const response of [await send(url, "current", undefined, { query: "?accountId=private-fixture-marker" }), await getWithBody(url, "{}")]) {
    assert.equal(response.status, 400); await assertDocumentedResponse(response, path);
  }
  for (const body of [{}, null, [], { sessionId, fence: "1" }, { sessionId, accountId }, { session: sessionId }, { sessionId, role: "Leader" }]) {
    const response = await send(url, "claim", body); assert.equal(response.status, 400, JSON.stringify(body));
    await assertDocumentedResponse(response, contract("claim"), "post");
  }
  for (const body of [{}, null, [], { sessionId }, { fence: "1" }, { sessionId, fence: "1", accountId }, { sessionId, fence: "1", force: true }]) {
    const response = await send(url, "release", body); assert.equal(response.status, 400, JSON.stringify(body));
    await assertDocumentedResponse(response, contract("release"), "post");
  }
  for (const action of ["claim", "release"]) {
    const body = action === "claim" ? { sessionId } : { sessionId, fence: "1" };
    for (const [extra, status] of [[{ query: "?role=Leader" }, 400], [{ headers: { "Content-Type": "text/plain" } }, 415], [{ raw: "{" }, 400]]) {
      const response = await send(url, action, body, extra); assert.equal(response.status, status, `${action} ${JSON.stringify(extra)}`);
      await assertDocumentedResponse(response, contract(action), "post");
    }
  }
  assert.equal(calls.length, 0);
});

test("speaker service failures use safe correlated errors", async () => {
  const { url } = await start();
  const service = app.get(SpeakerSlotService);
  for (const action of ["current", "claim", "release"]) {
    for (const status of [400, 401, 403, 404, 409, 503]) {
      service[action] = async () => { throw new HttpException("private-fixture-marker", status); };
      const response = await send(url, action, action === "current" ? undefined : action === "claim" ? { sessionId } : { sessionId, fence: "1" });
      assert.equal(response.status, status);
      const body = await assertDocumentedResponse(response, contract(action), method(action));
      assert.ok(!JSON.stringify(body).includes("private-fixture-marker")); assert.equal(body.speaker, undefined);
    }
  }
});

test("real speaker HTTP verification fails closed when disabled or opted in under production", async () => {
  for (const [mode, flag] of [["test", "false"], ["production", "true"]]) {
    process.env.NODE_ENV = mode; process.env.GROUPIFY_DEV_AUTH_ENABLED = flag;
    const { url } = await start(false);
    for (const action of ["current", "claim", "release"]) {
      const response = await send(url, action, action === "current" ? undefined : action === "claim" ? { sessionId } : { sessionId, fence: "1" });
      assert.equal(response.status, 503, action); await assertDocumentedResponse(response, contract(action), method(action));
    }
    await app.close(); app = undefined;
  }
});

test("speaker response contracts refuse other riders' control data shapes, extra fields and role drift", async () => {
  const headers = { "Content-Type": "application/json", "Cache-Control": "no-store", "X-Request-Id": communityId };
  const holder = { accountId, role: "Member", claimedAt: instant, control: null };
  await assertDocumentedResponse(new Response(JSON.stringify({ rideId, speaker: holder }), { headers }), path);
  for (const value of [{ rideId }, { rideId, speaker: { ...holder, role: "Admin" } }, { rideId, speaker: { ...holder, sessionId } },
    { rideId, speaker: { ...holder, control: { sessionId } } }, { rideId, speaker: { ...holder, control: { sessionId, fence: 7 } } },
    { rideId, speaker: { ...holder, control: { sessionId, fence: "0" } } }, { rideId, speaker: null, fence: "7" }]) {
    await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify(value), { headers }), path), JSON.stringify(value));
  }
  await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify({ rideId, speaker: null }), {
    headers: { "Content-Type": "application/json", "X-Request-Id": communityId } }), path));
  for (const value of [{}, { released: "yes" }, { released: true, speaker: null }]) {
    await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify(value), { headers }), contract("release"), "post"));
  }
});
