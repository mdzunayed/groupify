import assert from "node:assert/strict";
import { after, afterEach, before, beforeEach, test } from "node:test";
import { createRequire } from "node:module";
import { setTimeout as delay } from "node:timers/promises";
import { UnauthorizedException } from "@nestjs/common";
import pg from "pg";

import { leg } from "./polyline.mjs";

const require = createRequire(import.meta.url);
const { AccountAuthorizationService } = require("../dist/accounts/account-authorization.service.js");
const { CommunityCreationService } = require("../dist/communities/community-creation.service.js");
const { CommunityAuthorizationService } = require("../dist/communities/community-authorization.service.js");
const { RideCreationService } = require("../dist/rides/ride-creation.service.js");
const { RideLifecycleService } = require("../dist/rides/ride-lifecycle.service.js");
const { RideRouteService } = require("../dist/rides/ride-route.service.js");
const migration = require("../migrations/1795392000000_ride_route_plan.cjs");
const namesMigration = require("../migrations/1796128800000_ride_route_stop_names.cjs");
const roadMigration = require("../migrations/1796132400000_ride_route_road.cjs");
const savedMigration = require("../migrations/1796146800000_saved_routes.cjs");
const empty = { destination: null, breakpoints: [] };
const plan = { destination: { latitude: 23.8, longitude: 90.4 },
  breakpoints: [{ latitude: -90, longitude: -180 }, { latitude: 90, longitude: 180 }, { latitude: -90, longitude: -180 }] };
const named = { destination: { latitude: 23.8, longitude: 90.4, name: "Caf\u00e9 \u09b9\u09be\u099f" },
  breakpoints: [{ latitude: 23.7, longitude: 90.3 }, { latitude: 23.75, longitude: 90.35, name: "\u{1f3cd}".repeat(80) }] };
const road = { mode: "motorcycle", legs: [leg(plan.breakpoints[0], plan.breakpoints[1], 0),
  leg(plan.breakpoints[1], plan.breakpoints[2], 20000000), leg(plan.breakpoints[2], plan.destination, 1234)] };
function sql(step) { let value; step({ sql: (text) => { value = text; } }); return value; }
let admin;
let accounts;
let communities;
let identities;
let community;
let leader;
let coLeader;
let management;
let creation;
let rides;
let lifecycle;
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
async function fixtureCommunity(token) {
  const value = await creation.create(token, "Route fixture");
  communities.add(value.id);
  return value.id;
}
async function draft() { return rides.create("leader", community, { mode: "immediate" }); }
async function row(id) { return (await admin.query("SELECT * FROM rides WHERE id = $1", [id])).rows[0]; }
beforeEach(async () => {
  accounts = new Set(); communities = new Set(); identities = new Map();
  leader = await fixtureAccount("leader");
  coLeader = await fixtureAccount("co-leader");
  const member = await fixtureAccount("member");
  const authorization = new AccountAuthorizationService({ verifyBearer: async (token) => {
    const identity = identities.get(token);
    if (!identity) throw new UnauthorizedException();
    return identity;
  } });
  management = new CommunityAuthorizationService(authorization);
  creation = new CommunityCreationService(authorization);
  rides = new RideCreationService(management);
  lifecycle = new RideLifecycleService(management);
  routes = new RideRouteService(management);
  community = await fixtureCommunity("leader");
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader'), ($1, $3, 'Member')", [community, coLeader, member]);
});
afterEach(async () => {
  await admin.query("DELETE FROM rides WHERE community_id = ANY($1::uuid[])", [[...communities]]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])", [[...communities]]);
  await admin.query("DELETE FROM communities WHERE id = ANY($1::uuid[])", [[...communities]]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [[...accounts]]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [[...accounts]]);
});

test("authorized route replacement preserves coordinates, repeated points and order across both ride modes", async () => {
  const future = (await admin.query("SELECT clock_timestamp() + interval '1 day' AS instant")).rows[0].instant;
  for (const intent of [{ mode: "immediate" }, { mode: "scheduled", scheduledFor: future }]) {
    const ride = await rides.create("leader", community, intent);
    assert.deepEqual(await routes.get("leader", community, ride.id), { id: ride.id, communityId: community, revision: 0, ...empty, road: null });
    const saved = await routes.replace("co-leader", community.toUpperCase(), ride.id.toUpperCase(), { expectedRevision: 0, ...plan });
    assert.deepEqual(saved, { id: ride.id, communityId: community, revision: 1, ...plan, road: null });
    assert.deepEqual(await routes.get("leader", community, ride.id), saved);
    assert.deepEqual((await row(ride.id)).route_plan, plan);
    assert.equal((await row(ride.id)).state, "draft");
    assert.ok(Object.isFrozen(saved.breakpoints[0]));
    const cleared = await routes.replace("leader", community, ride.id, { expectedRevision: 1, ...empty });
    assert.deepEqual(cleared, { id: ride.id, communityId: community, revision: 2, ...empty, road: null });
    const restored = await routes.replace("leader", community, ride.id, { expectedRevision: 2, ...plan });
    await lifecycle.start("co-leader", community, ride.id);
    await lifecycle.end("leader", community, ride.id);
    assert.deepEqual(await routes.get("leader", community, ride.id), restored);
  }
});

test("stop names are saved normalized, only on the stops that have one, and read back unchanged", async () => {
  const ride = await draft();
  const saved = await routes.replace("leader", community, ride.id, { expectedRevision: 0,
    destination: { ...named.destination, name: " Cafe\u0301 \u09b9\u09be\u099f\u3000" },
    breakpoints: [{ ...named.breakpoints[0], name: null }, named.breakpoints[1]] });
  assert.deepEqual(saved, { id: ride.id, communityId: community, revision: 1, ...named, road: null });
  assert.deepEqual((await row(ride.id)).route_plan, named);
  assert.deepEqual(await routes.get("member", community, ride.id), saved);
  await assert.rejects(routes.replace("leader", community, ride.id, { expectedRevision: 1, ...named,
    breakpoints: [{ ...named.breakpoints[0], name: "Hill\nRoad" }] }), (error) => error.getStatus() === 400);
  assert.deepEqual((await row(ride.id)).route_plan, named);
});

test("a road route is saved with its stops, read back as saved, and cleared by a save without one", async () => {
  const ride = await draft();
  const saved = await routes.replace("co-leader", community, ride.id, { expectedRevision: 0, ...plan, road });
  assert.deepEqual(saved, { id: ride.id, communityId: community, revision: 1, ...plan, road });
  assert.deepEqual((await row(ride.id)).route_road, road);
  assert.deepEqual(await routes.get("member", community, ride.id), saved);
  await assert.rejects(routes.replace("leader", community, ride.id, { expectedRevision: 1, ...plan, road: { ...road, legs: road.legs.slice(1) } }),
    (error) => error.getStatus() === 400);
  assert.deepEqual(await routes.get("member", community, ride.id), saved);
  const cleared = await routes.replace("leader", community, ride.id, { expectedRevision: 1, ...plan });
  assert.equal(cleared.road, null);
  assert.equal((await row(ride.id)).route_road, null);
  await routes.replace("leader", community, ride.id, { expectedRevision: 2, ...plan, road });
  await lifecycle.start("leader", community, ride.id);
  await lifecycle.end("leader", community, ride.id);
  assert.deepEqual((await routes.get("member", community, ride.id)).road, road);
});

test("SQL constraints keep road routes well formed and in step with the stops", async () => {
  const ride = await draft();
  await admin.query("UPDATE rides SET route_plan = $2::jsonb, route_road = $3::jsonb WHERE id = $1", [ride.id, JSON.stringify(plan), JSON.stringify(road)]);
  const before = await row(ride.id);
  const [good] = road.legs;
  const last = (value) => ({ mode: "bicycle", legs: [good, good, value] });
  for (const value of [[], "road", {}, { ...road, extra: true }, { mode: "drive", legs: road.legs }, { mode: 5, legs: road.legs },
    { mode: "bicycle", legs: {} }, { mode: "bicycle", legs: road.legs.slice(1) }, { mode: "bicycle", legs: [...road.legs, good] },
    last(null), last({ ...good, extra: 1 }), last({ points: good.points }),
    ...[-1, 1.5, 20000001, "12"].map((distanceMeters) => last({ ...good, distanceMeters })),
    ...["", "???", "_p~iF ~ps|U", 5].map((points) => last({ distanceMeters: 1, points })),
    last({ distanceMeters: 1, points: "?".repeat(59990) })]) {
    await assert.rejects(admin.query("UPDATE rides SET route_road = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(value)]),
      (error) => error.code === "23514", JSON.stringify(value).slice(0, 80));
  }
  // The stops cannot change under a saved road route.
  for (const value of [empty, { ...plan, destination: null }, { ...plan, breakpoints: [...plan.breakpoints, plan.destination] }]) {
    await assert.rejects(admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(value)]),
      (error) => error.code === "23514");
  }
  assert.deepEqual(await row(ride.id), before);
});

test("route reads and writes retain account, membership and community isolation", async () => {
  const ride = await draft();
  const attempt = (token, scope = community, rideId = ride.id) => routes.replace(token, scope, rideId, { expectedRevision: 0, ...plan });
  await assert.rejects(attempt("member"), (error) => error.getStatus() === 403);
  assert.equal((await routes.get("member", community, ride.id)).revision, 0);
  await fixtureAccount("other");
  const other = await fixtureCommunity("other");
  await assert.rejects(attempt("leader", other), (error) => error.getStatus() === 403);
  await assert.rejects(attempt("other", other), (error) => error.getStatus() === 404);
  await assert.rejects(attempt("leader", community, "00000000-0000-4000-8000-000000000001"), (error) => error.getStatus() === 404);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [coLeader]);
  await assert.rejects(attempt("co-leader"), (error) => error.getStatus() === 403);
  await admin.query("DELETE FROM external_identities WHERE account_id = $1", [leader]);
  await assert.rejects(attempt("leader"), (error) => error.getStatus() === 403);
  await assert.rejects(attempt("rejected"), (error) => error.getStatus() === 401);
  assert.deepEqual((await row(ride.id)).route_plan, empty);
});

test("SQL constraints reject malformed route plans and revisions without partial replacement", async () => {
  const ride = await draft();
  const before = await row(ride.id);
  for (const value of [null, {}, [], { ...empty, extra: true }, { destination: null },
    { ...empty, destination: { latitude: 91, longitude: 0 } },
    { ...empty, destination: { latitude: "0", longitude: 0 } },
    { ...empty, destination: { latitude: 0, longitude: 0, altitude: 1 } },
    { ...empty, breakpoints: null }, { ...empty, breakpoints: [null] },
    { ...empty, breakpoints: [{ latitude: 0, longitude: -181 }] },
    // Stop names follow the API rule exactly: NFC text of 1 to 80 characters, trimmed, without control characters.
    ...[null, 5, "", "x".repeat(81), " Cafe", "Cafe ", "\u00a0Cafe", "Cafe\u3000", "Cafe\ufeff", "\u2028Cafe", "Ca\nfe", "Ca\u007ffe",
      "Ca\u0085fe", "Cafe\u0301", "\u0958"].flatMap((name) => [{ ...empty, destination: { latitude: 0, longitude: 0, name } },
      { ...empty, breakpoints: [{ latitude: 0, longitude: 0, name }] }])]) {
    await assert.rejects(admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(value)]), (error) => error.code === "23514");
  }
  await assert.rejects(admin.query("UPDATE rides SET route_plan = NULL WHERE id = $1", [ride.id]), (error) => error.code === "23502");
  await assert.rejects(admin.query("UPDATE rides SET route_revision = -1 WHERE id = $1", [ride.id]), (error) => error.code === "23514");
  assert.deepEqual(await row(ride.id), before);
});

test("stale or uncertain retries cannot overwrite a newer committed route", async () => {
  const ride = await draft();
  const saved = await routes.replace("leader", community, ride.id, { expectedRevision: 0, ...plan });
  for (const retry of [plan, empty]) {
    await assert.rejects(routes.replace("co-leader", community, ride.id, { expectedRevision: 0, ...retry }), (error) => error.getStatus() === 409);
  }
  assert.deepEqual(await routes.get("co-leader", community, ride.id), saved);
  await admin.query("UPDATE rides SET route_revision = 2147483647 WHERE id = $1", [ride.id]);
  await assert.rejects(routes.replace("leader", community, ride.id, { expectedRevision: 2147483647, ...empty }), (error) => error.getStatus() === 409);
});

test("concurrent writers with the same revision commit one complete plan", async () => {
  const ride = await draft();
  const outcomes = await Promise.allSettled([
    routes.replace("leader", community, ride.id, { expectedRevision: 0, ...plan }),
    routes.replace("co-leader", community, ride.id, { expectedRevision: 0, ...empty }),
  ]);
  const winners = outcomes.filter((value) => value.status === "fulfilled");
  const losers = outcomes.filter((value) => value.status === "rejected");
  assert.equal(winners.length, 1); assert.equal(losers.length, 1);
  assert.equal(losers[0].reason.getStatus(), 409);
  assert.deepEqual(await routes.get("leader", community, ride.id), winners[0].value);
  assert.equal((await row(ride.id)).route_revision, 1);
});

test("route replacement and start serialize, preserving the plan through completed history", async () => {
  const ride = await draft();
  const [replacement, start] = await Promise.allSettled([
    routes.replace("co-leader", community, ride.id, { expectedRevision: 0, ...plan }),
    lifecycle.start("leader", community, ride.id),
  ]);
  assert.equal(start.status, "fulfilled");
  const saved = await routes.get("leader", community, ride.id);
  if (replacement.status === "fulfilled") assert.deepEqual(saved, replacement.value);
  else { assert.equal(replacement.reason.getStatus(), 409); assert.equal(saved.revision, 0); }
  await assert.rejects(routes.replace("leader", community, ride.id, { expectedRevision: saved.revision, ...empty }), (error) => error.getStatus() === 409);
  await lifecycle.end("co-leader", community, ride.id);
  await assert.rejects(routes.replace("leader", community, ride.id, { expectedRevision: saved.revision, ...empty }), (error) => error.getStatus() === 409);
  assert.deepEqual(await routes.get("co-leader", community, ride.id), saved);
});

test("membership demotion waits for route commit and blocks subsequent writes and removal blocks reads", async () => {
  const ride = await draft();
  const writer = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await writer.connect();
  const pid = (await writer.query("SELECT pg_backend_pid() AS pid")).rows[0].pid;
  let enter; let release;
  const entered = new Promise((resolve) => { enter = resolve; });
  const barrier = new Promise((resolve) => { release = resolve; });
  const gated = new RideRouteService({ withManagementCapability: (...args) => management.withManagementCapability(...args.slice(0, 3), async (client, context) => {
    enter(); await barrier; return args[3](client, context);
  }) });
  const operation = gated.replace("co-leader", community, ride.id, { expectedRevision: 0, ...plan });
  operation.catch(() => undefined);
  let change;
  try {
    await Promise.race([entered, operation]);
    let settled = false;
    change = writer.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2", [community, coLeader]).finally(() => { settled = true; });
    change.catch(() => undefined);
    let waiting = false;
    const deadline = Date.now() + 1800;
    while (!settled && Date.now() < deadline) {
      if ((await admin.query("SELECT wait_event_type FROM pg_stat_activity WHERE pid = $1", [pid])).rows[0]?.wait_event_type === "Lock") { waiting = true; break; }
      await delay(10);
    }
    assert.ok(waiting, "PostgreSQL must observe demotion waiting on route management");
    release(); await operation; await change;
    assert.equal((await routes.get("co-leader", community, ride.id)).revision, 1);
    await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, coLeader]);
    await assert.rejects(routes.get("co-leader", community, ride.id), (error) => error.getStatus() === 403);
    await assert.rejects(routes.replace("co-leader", community, ride.id, { expectedRevision: 1, ...empty }), (error) => error.getStatus() === 403);
  } finally { release(); await operation.catch(() => undefined); await change?.catch(() => undefined); await writer.end(); }
});

test("deferred commit failures roll back plan and revision together", async () => {
  const ride = await draft();
  await admin.query(`CREATE FUNCTION fixture_reject_route_commit() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture rejection'; END $$;
    CREATE CONSTRAINT TRIGGER fixture_route_commit AFTER UPDATE ON rides DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_reject_route_commit()`);
  try {
    await assert.rejects(routes.replace("leader", community, ride.id, { expectedRevision: 0, ...plan }), (error) => error.getStatus() === 503 && error.cause === undefined);
    assert.deepEqual(await routes.get("leader", community, ride.id), { id: ride.id, communityId: community, revision: 0, ...empty, road: null });
  } finally { await admin.query("DROP TRIGGER fixture_route_commit ON rides; DROP FUNCTION fixture_reject_route_commit()"); }
});

test("names the database accepts read back unchanged through the API", async () => {
  const ride = await draft();
  for (const name of ["x".repeat(80), "Caf\u00e9", "\u09b9\u09be\u099f\u0996\u09cb\u09b2\u09be", "Mid\u00a0Road", "A\u200bB"]) {
    const value = { destination: { latitude: 23.8, longitude: 90.4, name }, breakpoints: [{ latitude: 23.7, longitude: 90.3, name }] };
    await admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(value)]);
    assert.deepEqual(await routes.get("leader", community, ride.id), { id: ride.id, communityId: community, revision: 0, ...value, road: null });
  }
});

test("the stop name migration refuses rollback while a stop has a name and otherwise restores unnamed points", async () => {
  const ride = await draft();
  const up = sql(namesMigration.up);
  const down = sql(namesMigration.down);
  await routes.replace("leader", community, ride.id, { expectedRevision: 0, ...named });
  for (const value of [named, { ...named, destination: { latitude: 23.8, longitude: 90.4 } }, { ...named, breakpoints: [] }]) {
    await admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(value)]);
    await admin.query("BEGIN");
    try { await assert.rejects(admin.query(down), (error) => error.code === "P0001" && error.message === "Stop name rollback requires routes without stop names"); }
    finally { await admin.query("ROLLBACK"); }
  }
  await admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(plan)]);
  await admin.query("BEGIN");
  try {
    await admin.query(down);
    await assert.rejects(admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(named)]),
      (error) => error.code === "23514");
  } finally { await admin.query("ROLLBACK"); }
  await admin.query("BEGIN");
  try {
    await admin.query(down);
    await admin.query(up);
    await admin.query(up);
    await admin.query("UPDATE rides SET route_plan = $2::jsonb WHERE id = $1", [ride.id, JSON.stringify(named)]);
    assert.deepEqual((await row(ride.id)).route_plan, named);
  } finally { await admin.query("ROLLBACK"); }
  assert.deepEqual((await row(ride.id)).route_plan, plan);
});

test("the road route migration refuses rollback while a ride has a road route", async () => {
  const ride = await draft();
  const up = sql(roadMigration.up);
  const down = sql(roadMigration.down);
  await routes.replace("leader", community, ride.id, { expectedRevision: 0, ...plan, road });
  await admin.query("BEGIN");
  try {
    await admin.query(sql(savedMigration.down));
    await assert.rejects(admin.query(down), (error) => error.code === "P0001" && error.message === "Road route rollback requires rides without saved road routes");
  } finally { await admin.query("ROLLBACK"); }
  await routes.replace("leader", community, ride.id, { expectedRevision: 1, ...plan });
  await admin.query("BEGIN");
  try {
    // Saved routes reuse the road route check, so they roll back first and reapply last.
    await admin.query(sql(savedMigration.down));
    await admin.query(down);
    assert.equal(Object.hasOwn(await row(ride.id), "route_road"), false);
    await admin.query(up);
    await admin.query(sql(savedMigration.up));
    assert.equal((await row(ride.id)).route_road, null);
  } finally { await admin.query("ROLLBACK"); }
  assert.deepEqual((await routes.get("leader", community, ride.id)).breakpoints, plan.breakpoints);
});

test("migration preserves existing rides and refuses downgrade after editing or clearing a plan", async () => {
  const ride = await draft();
  await lifecycle.start("leader", community, ride.id);
  await lifecycle.end("leader", community, ride.id);
  const before = await row(ride.id);
  const down = sql(migration.down);
  const up = sql(migration.up);
  await admin.query("BEGIN");
  try {
    // Later migrations roll back first and reapply last, as node-pg-migrate orders them.
    await admin.query(sql(savedMigration.down));
    await admin.query(sql(roadMigration.down));
    await admin.query(sql(namesMigration.down));
    await admin.query(down);
    assert.equal((await row(ride.id)).state, "completed");
    await admin.query(up);
    await admin.query(sql(namesMigration.up));
    await admin.query(sql(roadMigration.up));
    await admin.query(sql(savedMigration.up));
    assert.deepEqual(await row(ride.id), before);
    await admin.query("COMMIT");
  } catch (error) { await admin.query("ROLLBACK"); throw error; }
  const editable = await draft();
  await routes.replace("leader", community, editable.id, { expectedRevision: 0, ...plan });
  for (const revision of [1, 2]) {
    if (revision === 2) await routes.replace("leader", community, editable.id, { expectedRevision: 1, ...empty });
    await admin.query("BEGIN");
    try { await assert.rejects(admin.query(down), (error) => error.code === "P0001" && error.message === "Route rollback requires only untouched route plans"); }
    finally { await admin.query("ROLLBACK"); }
    assert.equal((await row(editable.id)).route_revision, revision);
  }
});
