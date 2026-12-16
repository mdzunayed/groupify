import assert from "node:assert/strict";
import { after, afterEach, before, beforeEach, test } from "node:test";
import { createRequire } from "node:module";
import { UnauthorizedException } from "@nestjs/common";
import pg from "pg";

import { leg } from "./polyline.mjs";

const require = createRequire(import.meta.url);
const { AccountAuthorizationService } = require("../dist/accounts/account-authorization.service.js");
const { SavedRoutesService, savedRouteLimit } = require("../dist/rides/saved-routes.service.js");
const migration = require("../migrations/1796146800000_saved_routes.cjs");
const stops = [{ latitude: 23.8, longitude: 90.4 }, { latitude: 23.75, longitude: 90.35, name: "Riverside Cafe" }, { latitude: 23.9, longitude: 90.5 }];
const route = { name: "  Sunday Hills Loop ", destination: stops[2], breakpoints: [stops[0], stops[1]],
  road: { mode: "motorcycle", legs: [leg(stops[0], stops[1], 6100), leg(stops[1], stops[2], 9100)] } };
function sql(step) { let value; step({ sql: (text) => { value = text; } }); return value; }
let admin;
let accounts;
let identities;
let rider;
let other;
let routes;

before(async () => {
  assert.ok(process.env.DATABASE_URL, "Use the disposable integration database");
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await admin.connect();
});
after(async () => { await admin?.end(); });
async function fixtureAccount(token) {
  const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id;
  accounts.add(id);
  const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
  identities.set(token, identity);
  await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)", [id, identity.provider, identity.issuer, identity.subject]);
  return id;
}
beforeEach(async () => {
  accounts = new Set(); identities = new Map();
  rider = await fixtureAccount("rider");
  other = await fixtureAccount("other");
  routes = new SavedRoutesService(new AccountAuthorizationService({ verifyBearer: async (token) => {
    const identity = identities.get(token);
    if (!identity) throw new UnauthorizedException();
    return identity;
  } }));
});
afterEach(async () => {
  await admin.query("DELETE FROM saved_routes WHERE account_id = ANY($1::uuid[])", [[...accounts]]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [[...accounts]]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [[...accounts]]);
});

test("a rider saves, lists and deletes their own routes, newest first, unseen by anyone else", async () => {
  assert.deepEqual(await routes.list("rider"), []);
  const saved = await routes.save("rider", route);
  assert.equal(saved.name, "Sunday Hills Loop");
  assert.deepEqual({ destination: saved.destination, breakpoints: saved.breakpoints, road: saved.road },
    { destination: route.destination, breakpoints: route.breakpoints, road: route.road });
  assert.ok(Object.isFrozen(saved.breakpoints[1]));
  const stopsOnly = await routes.save("rider", { name: "Cafe run", destination: null, breakpoints: [stops[1]], road: null });
  assert.equal(stopsOnly.road, null);
  assert.deepEqual((await routes.list("rider")).map((value) => value.id), [stopsOnly.id, saved.id]);
  assert.deepEqual(await routes.list("other"), []);
  await assert.rejects(routes.remove("other", saved.id), (error) => error.getStatus() === 404);
  await routes.remove("rider", saved.id.toUpperCase());
  await assert.rejects(routes.remove("rider", saved.id), (error) => error.getStatus() === 404);
  assert.deepEqual((await routes.list("rider")).map((value) => value.id), [stopsOnly.id]);
  await assert.rejects(routes.list("stranger"), UnauthorizedException);
});

test("a rider keeps at most the limit of saved routes, even when saves race", async () => {
  for (let index = 0; index < savedRouteLimit - 2; index++) await routes.save("rider", { name: `Route ${index}`, destination: stops[0], breakpoints: [] });
  const results = await Promise.allSettled([0, 1, 2, 3].map((index) => routes.save("rider", { name: `Race ${index}`, destination: stops[0], breakpoints: [] })));
  assert.equal(results.filter((value) => value.status === "fulfilled").length, 2);
  assert.ok(results.filter((value) => value.status === "rejected").every((value) => value.reason.getStatus() === 409));
  assert.equal((await routes.list("rider")).length, savedRouteLimit);
  assert.equal((await routes.save("other", { name: "Mine", destination: stops[0], breakpoints: [] })).name, "Mine");
});

test("only active accounts use saved routes", async () => {
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [rider]);
  await assert.rejects(routes.list("rider"), (error) => error.getStatus() === 403);
});

test("the database keeps saved routes in the ride route shape, and the rollback keeps riders' routes", async () => {
  const valid = JSON.stringify({ destination: stops[0], breakpoints: [] });
  const insert = (name, plan, road = null) => admin.query("INSERT INTO saved_routes (account_id, name, route_plan, route_road) VALUES ($1, $2, $3::jsonb, $4::jsonb)",
    [rider, name, plan, road]);
  for (const [name, plan, road] of [[" Loop", valid], ["", valid], ["x".repeat(81), valid], ["A\nB", valid],
    ["Loop", JSON.stringify({ destination: null, breakpoints: [] })], ["Loop", JSON.stringify({ destination: { latitude: 91, longitude: 0 }, breakpoints: [] })],
    ["Loop", valid, JSON.stringify({ mode: "motorcycle", legs: [leg(stops[0], stops[1])] })]]) {
    await assert.rejects(insert(name, plan, road), (error) => error.code === "23514");
  }
  const down = sql(migration.down);
  // With no saved routes the rollback drops the table; it is undone here so later checks keep it.
  await admin.query("BEGIN");
  try {
    await admin.query("DELETE FROM saved_routes");
    await admin.query(down);
    assert.equal((await admin.query("SELECT to_regclass('saved_routes') AS name")).rows[0].name, null);
  } finally { await admin.query("ROLLBACK"); }
  await insert("Loop", valid);
  await admin.query("BEGIN");
  try { await assert.rejects(admin.query(down), /Saved route rollback requires no saved routes/); }
  finally { await admin.query("ROLLBACK"); }
  assert.equal((await admin.query("SELECT count(*)::int AS count FROM saved_routes WHERE account_id = $1", [rider])).rows[0].count, 1);
});
