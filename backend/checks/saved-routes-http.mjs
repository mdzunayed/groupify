import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { NestFactory } from "@nestjs/core";

import { assertDocumentedResponse, assertSharedErrorResponse } from "./api-contract.mjs";
import { leg } from "./polyline.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { SavedRoutesService } = require("../dist/rides/saved-routes.service.js");
const id = "11111111-1111-4111-8111-111111111111";
const stops = [{ latitude: 23.8, longitude: 90.4 }, { latitude: 23.9, longitude: 90.5, name: "Riverside Cafe" }];
const stored = { id, name: "Sunday Hills Loop", destination: stops[1], breakpoints: [stops[0]],
  road: { mode: "motorcycle", legs: [leg(stops[0], stops[1], 15200)] }, createdAt: "2026-12-15T04:00:00.000Z" };
const shown = { ...stored, destination: stops[1], breakpoints: [{ ...stops[0], name: null }] };
let app;
afterEach(async () => { await app?.close(); app = undefined; });

function service() {
  let queries = 0;
  const value = new SavedRoutesService({ withActiveAccount: async (_authorization, operation) =>
    operation({ query: async () => { queries += 1; throw new Error("Unexpected SQL before validation"); } }, { id: "fixture-account" }) });
  return { value, noQueries: () => assert.equal(queries, 0) };
}

test("invalid saved routes and route ids fail before any SQL", async () => {
  const { value, noQueries } = service();
  const base = { name: "Loop", destination: stops[1], breakpoints: [stops[0]] };
  for (const body of [undefined, null, [], {}, { ...base, name: " " }, { ...base, name: "x".repeat(81) }, { ...base, name: "A\nB" },
    { ...base, name: 1 }, { name: "Loop", destination: null, breakpoints: [] }, { ...base, breakpoints: "none" },
    { ...base, destination: { latitude: 91, longitude: 0 } }, { ...base, accountId: id }, { ...base, expectedRevision: 0 },
    { ...base, road: { mode: "car", legs: [leg(stops[0], stops[1])] } }, { ...base, road: { mode: "bicycle", legs: [] } }]) {
    await assert.rejects(value.save("fixture", body), (error) => error.getStatus() === 400);
  }
  for (const routeId of [undefined, "", "not-a-route", `${id}x`]) await assert.rejects(value.remove("fixture", routeId), (error) => error.getStatus() === 400);
  noQueries();
});

async function start() {
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  app = await NestFactory.create(AppModule, { logger: false });
  const calls = [];
  const routes = app.get(SavedRoutesService);
  routes.list = async (...args) => { calls.push({ method: "list", args }); return [stored]; };
  routes.save = async (...args) => { calls.push({ method: "save", args }); return stored; };
  routes.remove = async (...args) => { calls.push({ method: "remove", args }); };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), calls };
}

test("saved route responses match the contract with no-store", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  const list = await fetch(`${url}/v1/me/routes`, { headers });
  assert.equal(list.status, 200);
  assert.deepEqual(await assertDocumentedResponse(list, "/v1/me/routes"), { routes: [shown] });
  const body = { name: "Sunday Hills Loop", destination: stops[1], breakpoints: [stops[0]] };
  const saved = await fetch(`${url}/v1/me/routes`, { method: "POST", headers: { ...headers, "Content-Type": "application/json" }, body: JSON.stringify(body) });
  assert.equal(saved.status, 201);
  assert.deepEqual(await assertDocumentedResponse(saved, "/v1/me/routes", "post"), shown);
  const removed = await fetch(`${url}/v1/me/routes/${id}`, { method: "DELETE", headers });
  assert.equal(removed.status, 204);
  await assertDocumentedResponse(removed, "/v1/me/routes/{routeId}", "delete");
  for (const response of [list, saved, removed]) assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(calls.map((call) => call.method), ["list", "save", "remove"]);
  assert.ok(calls.every((call) => call.args[0] === headers.Authorization));
  assert.deepEqual(calls[1].args[1], body);
  assert.equal(calls[2].args[1], id);
});

test("saved route requests refuse queries, bodies on reads and non-JSON writes", async () => {
  const { url, calls } = await start();
  const headers = { Authorization: "Bearer fixture-only-marker" };
  for (const response of [await fetch(`${url}/v1/me/routes?limit=1`, { headers }),
    await fetch(`${url}/v1/me/routes/${id}`, { method: "DELETE", headers: { ...headers, "Content-Type": "application/json" }, body: "{}" }),
    await fetch(`${url}/v1/me/routes?x=1`, { method: "POST", headers: { ...headers, "Content-Type": "application/json" }, body: "{}" })]) {
    assert.equal(response.status, 400);
    await assertSharedErrorResponse(response);
  }
  const text = await fetch(`${url}/v1/me/routes`, { method: "POST", headers: { ...headers, "Content-Type": "text/plain" }, body: "{}" });
  assert.equal(text.status, 415);
  await assertSharedErrorResponse(text);
  assert.deepEqual(calls, []);
});
