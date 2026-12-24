import assert from "node:assert/strict";
import { afterEach, test } from "node:test";
import { createRequire } from "node:module";
import { UnauthorizedException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import { assertDocumentedResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { AccountAuthorizationService } = require("../dist/accounts/account-authorization.service.js");
const token = "fcm-token:APA91b_example-Token.1";
const path = "/v1/me/push-device";
let app;
afterEach(async () => { await app?.close(); app = undefined; });

/** Real controller and service; only the account check and its SQL client are replaced. */
async function start() {
  app = await NestFactory.create(AppModule, { logger: false });
  const queries = [];
  app.get(AccountAuthorizationService).withActiveAccount = async (authorization, operation) => {
    if (authorization !== "Bearer fixture-only-marker") throw new UnauthorizedException();
    return operation({ query: async (text, values) => { queries.push([text.replace(/\s+/g, " ").trim(), values]); return { rows: [], rowCount: 0 }; } },
      { id: "fixture-account" });
  };
  await app.listen(0, "127.0.0.1");
  return { url: await app.getUrl(), queries };
}
function send(url, method, body, extra = {}) {
  return fetch(`${url}${path}${extra.query ?? ""}`, {
    method,
    headers: { Authorization: extra.authorization ?? "Bearer fixture-only-marker", "Content-Type": extra.contentType ?? "application/json" },
    body: extra.raw ?? JSON.stringify(body),
  });
}

test("a signed-in rider registers and removes this phone's token", async () => {
  const { url, queries } = await start();
  let response = await send(url, "PUT", { token, platform: "android" });
  assert.equal(response.status, 204);
  assert.equal(response.headers.get("cache-control"), "no-store");
  await assertDocumentedResponse(response, path, "put");
  assert.match(queries[0][0], /^INSERT INTO push_devices/);
  assert.deepEqual(queries[0][1], [token, "fixture-account", "android"]);
  // Only the ten phones seen most recently stay registered.
  assert.match(queries[1][0], /^DELETE FROM push_devices WHERE token IN/);
  assert.deepEqual(queries[1][1], ["fixture-account", 10]);

  response = await send(url, "DELETE", { token });
  assert.equal(response.status, 204);
  await assertDocumentedResponse(response, path, "delete");
  assert.deepEqual(queries[2], ["DELETE FROM push_devices WHERE token = $1 AND account_id = $2", [token, "fixture-account"]]);
});

test("malformed requests are refused before any SQL", async () => {
  const { url, queries } = await start();
  for (const [method, body, extra, status] of [
    ["PUT", { token, platform: "web" }, {}, 400],
    ["PUT", { token: "has space", platform: "ios" }, {}, 400],
    ["PUT", { token: "x".repeat(4097), platform: "ios" }, {}, 400],
    ["PUT", { token, platform: "ios", extra: 1 }, {}, 400],
    ["PUT", { token }, {}, 400],
    ["PUT", { token, platform: "ios" }, { query: "?token=x" }, 400],
    ["PUT", { token, platform: "ios" }, { contentType: "text/plain" }, 415],
    ["DELETE", { token, platform: "ios" }, {}, 400],
    ["DELETE", { token: 7 }, {}, 400],
  ]) {
    const response = await send(url, method, body, extra);
    assert.equal(response.status, status, `${method} ${JSON.stringify(body)}`);
    await assertDocumentedResponse(response, path, method.toLowerCase());
  }
  assert.equal(queries.length, 0);
  const response = await send(url, "PUT", { token, platform: "ios" }, { authorization: "Bearer other" });
  assert.equal(response.status, 401);
});
