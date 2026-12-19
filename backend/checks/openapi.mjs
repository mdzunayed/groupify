import assert from "node:assert/strict";
import { after, before, test } from "node:test";
import { createRequire } from "node:module";

import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse, loadContract } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { HealthService } = require("../dist/health.service.js");
let app;
let baseUrl;
let ready = false;

before(async () => {
  app = await NestFactory.create(AppModule, { logger: false });
  // Route/schema proof only: this deliberately does not prove real dependencies.
  app.get(HealthService).ready = async () => ready;
  await app.listen(0, "127.0.0.1");
  baseUrl = await app.getUrl();
});
after(async () => { if (app) await app.close(); });

test("the OpenAPI document describes implemented health, development account/profile community creation and scoped ride commands", async () => {
  const document = await loadContract();
  assert.equal(document.openapi, "3.0.3");
  assert.deepEqual(Object.keys(document.paths).sort(), ["/health/live", "/health/ready", "/v1/accounts/bootstrap", "/v1/auth/deactivation/challenge", "/v1/auth/deactivation/confirm", "/v1/auth/deletion/challenge", "/v1/auth/deletion/confirm", "/v1/auth/login", "/v1/auth/logout", "/v1/auth/phone/challenge", "/v1/auth/phone/link/challenge", "/v1/auth/phone/link/confirm", "/v1/auth/phone/register", "/v1/auth/phone/verify", "/v1/auth/recovery/challenge", "/v1/auth/recovery/confirm", "/v1/auth/register", "/v1/auth/session", "/v1/auth/verify", "/v1/communities", "/v1/communities/{communityId}/announcements", "/v1/communities/{communityId}/description", "/v1/communities/{communityId}/invitations", "/v1/communities/{communityId}/join", "/v1/communities/{communityId}/leave", "/v1/communities/{communityId}/members", "/v1/communities/{communityId}/members/{accountId}", "/v1/communities/{communityId}/members/{accountId}/photo", "/v1/communities/{communityId}/ride-events", "/v1/communities/{communityId}/rides", "/v1/communities/{communityId}/rides/history", "/v1/communities/{communityId}/rides/history/stats", "/v1/communities/{communityId}/rides/{rideId}", "/v1/communities/{communityId}/rides/{rideId}/emergencies", "/v1/communities/{communityId}/rides/{rideId}/emergencies/active", "/v1/communities/{communityId}/rides/{rideId}/emergencies/history", "/v1/communities/{communityId}/rides/{rideId}/emergencies/receipts", "/v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/receipts", "/v1/communities/{communityId}/rides/{rideId}/emergencies/{emergencyId}/resolve", "/v1/communities/{communityId}/rides/{rideId}/end", "/v1/communities/{communityId}/rides/{rideId}/going", "/v1/communities/{communityId}/rides/{rideId}/join", "/v1/communities/{communityId}/rides/{rideId}/leave", "/v1/communities/{communityId}/rides/{rideId}/location-consent", "/v1/communities/{communityId}/rides/{rideId}/location-samples", "/v1/communities/{communityId}/rides/{rideId}/locations", "/v1/communities/{communityId}/rides/{rideId}/messages", "/v1/communities/{communityId}/rides/{rideId}/messages/announcements", "/v1/communities/{communityId}/rides/{rideId}/messages/receipts", "/v1/communities/{communityId}/rides/{rideId}/messages/{messageId}/receipts", "/v1/communities/{communityId}/rides/{rideId}/participants", "/v1/communities/{communityId}/rides/{rideId}/route", "/v1/communities/{communityId}/rides/{rideId}/speaker", "/v1/communities/{communityId}/rides/{rideId}/speaker/claim", "/v1/communities/{communityId}/rides/{rideId}/speaker/release", "/v1/communities/{communityId}/rides/{rideId}/start", "/v1/communities/{communityId}/visibility", "/v1/discover/communities", "/v1/invitations/{code}", "/v1/invitations/{code}/accept", "/v1/me/activity", "/v1/me/communities", "/v1/me/profile", "/v1/me/profile/photo", "/v1/me/rides", "/v1/me/rides/history", "/v1/me/rides/history/stats", "/v1/me/routes", "/v1/me/routes/{routeId}"].sort());
  assert.deepEqual(document.security, []);
  for (const path of ["/v1/auth/register", "/v1/auth/login", "/v1/auth/verify"]) assert.deepEqual(document.paths[path].post.security, []);
  for (const path of ["/v1/auth/register", "/v1/auth/login", "/v1/auth/verify"]) assert.ok(document.paths[path].post.responses["429"]);
  for (const path of ["/v1/auth/phone/challenge", "/v1/auth/phone/verify", "/v1/auth/phone/register"]) {
    assert.deepEqual(document.paths[path].post.security, []);
    assert.ok(document.paths[path].post.responses["429"]);
  }
  for (const path of ["/v1/auth/phone/link/challenge", "/v1/auth/phone/link/confirm"]) assert.deepEqual(document.paths[path].post.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/auth/session"].get.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/auth/logout"].post.security, [{ DevelopmentBearer: [] }]);
  for (const path of ["/v1/auth/deactivation/challenge", "/v1/auth/deactivation/confirm"]) assert.deepEqual(document.paths[path].post.security, [{ DevelopmentBearer: [] }]);
  for (const path of ["/v1/auth/deletion/challenge", "/v1/auth/deletion/confirm"]) assert.deepEqual(document.paths[path].post.security, [{ DevelopmentBearer: [] }]);
  for (const path of ["/v1/auth/recovery/challenge", "/v1/auth/recovery/confirm"]) assert.deepEqual(document.paths[path].post.security, []);
  assert.deepEqual(document.paths["/v1/accounts/bootstrap"].post.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/communities"].post.security, [{ DevelopmentBearer: [] }]);
  for (const path of ["/v1/communities/{communityId}/members", "/v1/communities/{communityId}/members/{accountId}/photo"]) assert.deepEqual(document.paths[path].get.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/communities/{communityId}/description"].put.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/communities/{communityId}/visibility"].put.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/communities/{communityId}/join"].post.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/discover/communities"].get.security, [{ DevelopmentBearer: [] }]);
  for (const method of ["get", "post"]) assert.deepEqual(document.paths["/v1/communities/{communityId}/announcements"][method].security, [{ DevelopmentBearer: [] }]);
  for (const method of ["put", "delete"]) assert.deepEqual(document.paths["/v1/communities/{communityId}/rides/{rideId}/going"][method].security, [{ DevelopmentBearer: [] }]);
  for (const method of ["get", "post", "patch"]) assert.deepEqual(document.paths["/v1/me/communities", "/v1/me/profile"][method].security, [{ DevelopmentBearer: [] }]);
  for (const method of ["get", "put", "delete"]) assert.deepEqual(document.paths["/v1/me/profile/photo"][method].security, [{ DevelopmentBearer: [] }]);
  for (const method of ["get", "post"]) assert.deepEqual(document.paths["/v1/me/routes"][method].security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/me/routes/{routeId}"].delete.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/me/activity"].get.security, [{ DevelopmentBearer: [] }]);
  for (const path of Object.keys(document.paths).filter((path) => path.includes("/rides"))) for (const operation of Object.values(document.paths[path])) assert.deepEqual(operation.security, [{ DevelopmentBearer: [] }]);
  assert.deepEqual(document.paths["/v1/communities/{communityId}/ride-events"].get.security, [{ DevelopmentBearer: [] }]);
  for (const operation of Object.values(document.paths["/v1/communities/{communityId}/rides/{rideId}/location-consent"])) {
    assert.deepEqual(operation.security, [{ DevelopmentBearer: [] }]);
  }
  assert.equal(document.servers, undefined);
});

test("live HTTP liveness matches the documented payload and headers", async () => {
  const response = await fetch(`${baseUrl}/health/live`);
  assert.equal(response.status, 200);
  await assertDocumentedResponse(response, "/health/live");
});

test("readiness responses match the contract for controlled success and failure", async () => {
  for (const healthy of [false, true]) {
    ready = healthy;
    const response = await fetch(`${baseUrl}/health/ready`);
    assert.equal(response.status, healthy ? 200 : 503);
    await assertDocumentedResponse(response, "/health/ready");
  }
});

test("an unmatched route uses the documented shared error schema", async () => {
  await assertSharedErrorResponse(await fetch(`${baseUrl}/missing`));
});

test("response validation rejects payload, header and correlation drift", async () => {
  const id = "11111111-1111-4111-8111-111111111111";
  const headers = { "Content-Type": "application/json", "X-Request-Id": id };
  for (const body of [{ status: "wrong" }, { status: "ok", accidentalData: true }]) {
    await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify(body), { headers }), "/health/live"));
  }
  await assert.rejects(assertDocumentedResponse(new Response('{"status":"ok"}', {
    headers: { ...headers, "X-Request-Id": "invalid" },
  }), "/health/live"));
  await assert.rejects(assertDocumentedResponse(new Response('{"status":"ok"}', {
    headers: { "Content-Type": "application/json" },
  }), "/health/live"));
  const body = { statusCode: 503, code: "SERVICE_UNAVAILABLE", message: "Safe error", requestId: id };
  const errorHeaders = { ...headers, "Cache-Control": "no-store" };
  for (const drift of [
    { body: { ...body, statusCode: 500 }, headers: errorHeaders },
    { body: { ...body, code: "INTERNAL_ERROR" }, headers: errorHeaders },
    { body: { ...body, requestId: "22222222-2222-4222-8222-222222222222" }, headers: errorHeaders },
    { body, headers: headers },
  ]) {
    await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify(drift.body), {
      status: 503, headers: drift.headers,
    }), "/health/ready"));
  }
});

test("the conditional profile contract requires bodyless responses and current no-store edit metadata", async () => {
  const profileId = "11111111-1111-4111-8111-111111111111";
  const headers = { "X-Request-Id": profileId, "Cache-Control": "no-store", ETag: `"profile-${profileId}-1"` };
  assert.equal(await assertDocumentedResponse(new Response(null, { status: 304, headers }), "/v1/me/profile"), null);
  for (const drift of [{ ...headers, ETag: 'W/"private-fixture-marker"' }, { ...headers, "Cache-Control": "public" }, { ETag: headers.ETag, "Cache-Control": "no-store" }]) {
    await assert.rejects(assertDocumentedResponse(new Response(null, { status: 304, headers: drift }), "/v1/me/profile"));
  }
  await assert.rejects(assertDocumentedResponse({ status: 304, headers: new Headers(headers), clone: () => new Response("unexpected body") }, "/v1/me/profile"));
});
