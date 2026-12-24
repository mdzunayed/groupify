import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { ForbiddenException, NotFoundException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import { assertDocumentedResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { ActiveRideAuthorizationService } = require("../dist/rides/active-ride-authorization.service.js");
const { VoiceTokenService, voiceUid, joinSeconds, publishSeconds } = require("../dist/ptt/voice-token.service.js");
const { AccessToken2 } = require("agora-token/src/AccessToken2");

const communityId = "11111111-1111-4111-8111-111111111111";
const rideId = "22222222-2222-4222-8222-222222222222";
const accountId = "33333333-3333-4333-8333-333333333333";
const sessionId = "44444444-4444-4444-8444-444444444444";
const otherSession = "55555555-5555-4555-8555-555555555555";
const appId = "0123456789abcdef0123456789abcdef";
const certificate = "fedcba9876543210fedcba9876543210";
const path = "/v1/communities/{communityId}/rides/{rideId}/voice/token";
const url = (base) => `${base}/v1/communities/${communityId}/rides/${rideId}/voice/token`;
const now = Date.parse("2099-01-01T00:00:00.000Z");
let app;
afterEach(async () => { await app?.close(); app = undefined; });

/** Real controller and token builder; only ride authorization and the slot read are replaced. */
async function start({ settings = { appId, certificate }, holder = null, failure } = {}) {
  app = await NestFactory.create(AppModule, { logger: false });
  const rides = app.get(ActiveRideAuthorizationService);
  rides.withParticipant = async (_authorization, community, ride, operation) => {
    if (failure) throw failure;
    return operation({ query: async () => ({ rows: holder ? [holder] : [] }) }, { accountId, communityId: community, rideId: ride, role: "Member" });
  };
  const service = new VoiceTokenService(rides, settings, () => now);
  app.get(VoiceTokenService).issue = service.issue.bind(service);
  Object.defineProperty(app.get(VoiceTokenService), "configured", { get: () => service.configured });
  await app.listen(0, "127.0.0.1");
  return await app.getUrl();
}
const ask = (base, body = { sessionId }, extra = {}) => fetch(`${url(base)}${extra.query ?? ""}`, {
  method: "POST", headers: { Authorization: "Bearer fixture-only-marker", "Content-Type": extra.contentType ?? "application/json" },
  body: JSON.stringify(body) });
function privileges(token) {
  const parsed = new AccessToken2();
  assert.ok(parsed.from_string(token));
  assert.equal(parsed.services.length, 1);
  return { privileges: parsed.services[0].__privileges, channel: String(parsed.services[0].__channel_name), uid: String(parsed.services[0].__uid),
    issueTs: parsed.issueTs, expire: parsed.expire };
}

test("a listener gets a join-only token bound to the ride channel and this session", async () => {
  const base = await start({ holder: { speaker_account_id: accountId, session_id: otherSession } });
  const response = await ask(base);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get("cache-control"), "no-store");
  const body = await assertDocumentedResponse(response, path, "post");
  assert.equal(body.appId, appId);
  assert.equal(body.channel, `ride-${rideId}`);
  assert.equal(body.uid, voiceUid(accountId, sessionId));
  assert.equal(body.canPublish, false);
  assert.equal(body.publishUntil, null);
  assert.equal(body.expiresAt, new Date(now + joinSeconds * 1000).toISOString());
  const token = privileges(body.token);
  assert.deepEqual(token.privileges, { 1: joinSeconds }, "Join only: no audio, video or data publishing");
  assert.equal(token.channel, `ride-${rideId}`);
  assert.equal(token.uid, String(body.uid));
  assert.equal(token.issueTs, now / 1000);
  assert.equal(token.expire, joinSeconds);
});

test("the session holding the floor also gets 30 seconds of audio publishing, and nothing else", async () => {
  const base = await start({ holder: { speaker_account_id: accountId, session_id: sessionId } });
  const body = await assertDocumentedResponse(await ask(base, { sessionId: sessionId.toUpperCase() }), path, "post");
  assert.equal(body.canPublish, true);
  assert.equal(body.publishUntil, new Date(now + publishSeconds * 1000).toISOString());
  assert.equal(body.uid, voiceUid(accountId, sessionId));
  assert.deepEqual(privileges(body.token).privileges, { 1: joinSeconds, 2: publishSeconds });
});

test("an unconfigured server answers 503 and malformed requests are refused", async () => {
  let base = await start({ settings: {} });
  let response = await ask(base);
  assert.equal(response.status, 503);
  await assertDocumentedResponse(response, path, "post");
  await app.close(); app = undefined;
  base = await start({ settings: { appId, certificate: "short" } });
  assert.equal((await ask(base)).status, 503);
  await app.close(); app = undefined;

  base = await start();
  for (const [body, extra, status] of [[{ sessionId: "nope" }, {}, 400], [{ sessionId, extra: 1 }, {}, 400], [{}, {}, 400],
    [{ sessionId }, { query: "?x=1" }, 400], [{ sessionId }, { contentType: "text/plain" }, 415]]) {
    response = await ask(base, body, extra);
    assert.equal(response.status, status, JSON.stringify(body));
    await assertDocumentedResponse(response, path, "post");
  }
});

test("only current participants of an active ride get a token", async () => {
  for (const [failure, status] of [[new ForbiddenException("private"), 403], [new NotFoundException("private"), 404]]) {
    const base = await start({ failure });
    const response = await ask(base);
    assert.equal(response.status, status);
    assert.ok(!(await response.text()).includes("private"));
    await app.close(); app = undefined;
  }
});

test("agora user ids are stable, non-zero and differ per session", () => {
  assert.equal(voiceUid(accountId, sessionId), voiceUid(accountId.toUpperCase(), sessionId.toUpperCase()));
  assert.notEqual(voiceUid(accountId, sessionId), voiceUid(accountId, otherSession));
  assert.ok(voiceUid(accountId, sessionId) > 0);
});
