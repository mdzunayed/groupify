import assert from "node:assert/strict";
import { after, afterEach, before, beforeEach, test } from "node:test";
import { createRequire } from "node:module";
import { UnauthorizedException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import pg from "pg";

import { assertDocumentedResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { DevelopmentIdentityService } = require("../dist/identity/development-identity.service.js");
const { RideCreationService } = require("../dist/rides/ride-creation.service.js");
const { RideLifecycleService } = require("../dist/rides/ride-lifecycle.service.js");
const { RideParticipationService } = require("../dist/rides/ride-participation.service.js");
const { databaseRecipients } = require("../dist/push/push-notifier.service.js");
const migration = require("../migrations/1796154000000_push_devices.cjs");
const actorNames = ["leader", "member", "rider", "outsider"];
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app, url, admin, actors, accounts, communityId, rides;

function sql(step) {
  const statements = [];
  step({ sql: (text) => statements.push(text) });
  return statements.join("\n");
}

before(async () => {
  assert.ok(process.env.DATABASE_URL, "Use the disposable integration database");
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  process.env.NODE_ENV = "test";
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await admin.connect();
  app = await NestFactory.create(AppModule, { logger: false });
  // Upstream identity alone is mocked; HTTP, account state, SQL constraints and cascades remain real.
  app.get(DevelopmentIdentityService).verifyBearer = async (authorization) => {
    const identity = actors.get(authorization);
    if (!identity) throw new UnauthorizedException("private-fixture-marker");
    return identity;
  };
  await app.listen(0, "127.0.0.1");
  url = await app.getUrl();
});
after(async () => {
  await app?.close(); await admin?.end();
  for (const [key, value] of Object.entries(previous)) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
});
beforeEach(async () => {
  actors = new Map(); accounts = {}; rides = [];
  for (const name of actorNames) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id;
    accounts[name] = id;
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(`Bearer ${name}`, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)",
      [id, identity.provider, identity.issuer, identity.subject]);
  }
  communityId = (await admin.query("INSERT INTO communities (name, created_by) VALUES ('Sunday Riders', $1) RETURNING id", [accounts.leader])).rows[0].id;
  await admin.query(`INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Leader'), ($1, $3, 'Member'), ($1, $4, 'Member')`,
    [communityId, accounts.leader, accounts.member, accounts.rider]);
});
afterEach(async () => {
  const ids = Object.values(accounts);
  await admin.query("DELETE FROM push_devices WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM ride_participants WHERE ride_id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM ride_creation_requests WHERE community_id = $1", [communityId]);
  await admin.query("DELETE FROM rides WHERE id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1", [communityId]);
  await admin.query("DELETE FROM communities WHERE id = $1", [communityId]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [ids]);
});

const register = (actor, token, platform = "android") => fetch(`${url}/v1/me/push-device`, {
  method: "PUT", headers: { Authorization: `Bearer ${actor}`, "Content-Type": "application/json" }, body: JSON.stringify({ token, platform }) });
const remove = (actor, token) => fetch(`${url}/v1/me/push-device`, {
  method: "DELETE", headers: { Authorization: `Bearer ${actor}`, "Content-Type": "application/json" }, body: JSON.stringify({ token }) });
const devices = async () => (await admin.query("SELECT token, account_id, platform FROM push_devices WHERE account_id = ANY($1::uuid[]) ORDER BY token",
  [Object.values(accounts)])).rows;

test("a token belongs to one account at a time and only its account removes it", async () => {
  let response = await register("member", "phone-1");
  assert.equal(response.status, 204);
  await assertDocumentedResponse(response, "/v1/me/push-device", "put");
  assert.equal((await register("member", "phone-1", "ios")).status, 204);
  assert.deepEqual(await devices(), [{ token: "phone-1", account_id: accounts.member, platform: "ios" }]);
  // Someone else signs in on the same phone: the token moves to them.
  assert.equal((await register("rider", "phone-1")).status, 204);
  assert.deepEqual(await devices(), [{ token: "phone-1", account_id: accounts.rider, platform: "android" }]);
  response = await remove("member", "phone-1");
  assert.equal(response.status, 204);
  assert.equal((await devices()).length, 1, "Another account's token stays");
  assert.equal((await remove("rider", "phone-1")).status, 204);
  assert.deepEqual(await devices(), []);
});

test("an account keeps its ten most recently seen phones", async () => {
  for (let index = 0; index < 11; index += 1) assert.equal((await register("member", `phone-${String(index).padStart(2, "0")}`)).status, 204);
  const tokens = (await devices()).map((row) => row.token);
  assert.equal(tokens.length, 10);
  assert.ok(!tokens.includes("phone-00"));
});

test("deactivation and account deletion forget the account's phones", async () => {
  await register("member", "phone-a");
  await register("rider", "phone-b");
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts.member]);
  assert.equal((await register("member", "phone-c")).status, 403);
  await admin.query("DELETE FROM external_identities WHERE account_id = $1", [accounts.rider]);
  await admin.query("DELETE FROM community_memberships WHERE account_id = $1", [accounts.rider]);
  await admin.query("DELETE FROM accounts WHERE id = $1", [accounts.rider]);
  delete accounts.rider;
  assert.deepEqual((await devices()).map((row) => row.token), ["phone-a"]);
});

test("recipients are the other participants, or for a start the other members, with registered phones", async () => {
  const ride = (await app.get(RideCreationService).create("Bearer leader", communityId, { mode: "immediate" })).id;
  rides.push(ride);
  await app.get(RideLifecycleService).start("Bearer leader", communityId, ride);
  await app.get(RideParticipationService).join("Bearer leader", communityId, ride);
  await app.get(RideParticipationService).join("Bearer member", communityId, ride);
  for (const [actor, token] of [["leader", "phone-leader"], ["member", "phone-member"], ["rider", "phone-rider"], ["outsider", "phone-outsider"]]) {
    assert.equal((await register(actor, token)).status, 204);
  }
  const sos = await databaseRecipients({ type: "sos", communityId, rideId: ride, actorAccountId: accounts.leader });
  assert.deepEqual(sos.map((row) => row.token), ["phone-member"]);
  assert.equal(sos[0].community_name, "Sunday Riders");
  const started = await databaseRecipients({ type: "ride_started", communityId, rideId: ride, actorAccountId: accounts.leader });
  assert.deepEqual(started.map((row) => row.token).sort(), ["phone-member", "phone-rider"]);
  await app.get(RideParticipationService).leave("Bearer member", communityId, ride);
  assert.deepEqual(await databaseRecipients({ type: "chat", communityId, rideId: ride, actorAccountId: accounts.leader }), []);
});

test("rollback refuses registered phones", async () => {
  await register("member", "phone-a");
  await assert.rejects(admin.query(sql(migration.down)), /Push device rollback requires no registered devices/);
});
