import assert from "node:assert/strict";
import { after, afterEach, before, beforeEach, test } from "node:test";
import { randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import { UnauthorizedException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import pg from "pg";

import { assertDocumentedResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { DevelopmentIdentityService } = require("../dist/identity/development-identity.service.js");
const { CommunityCreationService } = require("../dist/communities/community-creation.service.js");
const { discoverPageSize } = require("../dist/communities/community-discovery.service.js");
const migration = require("../migrations/1796154000000_community_visibility.cjs");
const leader = "Bearer discover-leader", coLeader = "Bearer discover-co-leader", member = "Bearer discover-member",
  rider = "Bearer discover-rider", other = "Bearer discover-other";
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
function sql(step) { let value; step({ sql: (text) => { value = text; } }); return value; }
let app, url, admin, actors, accounts, community;

before(async () => {
  assert.ok(process.env.DATABASE_URL, "Use the disposable integration database");
  process.env.NODE_ENV = "test"; process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  admin = new pg.Client({ connectionString: process.env.DATABASE_URL }); await admin.connect();
  app = await NestFactory.create(AppModule, { logger: false });
  app.get(DevelopmentIdentityService).verifyBearer = async (header) => {
    const identity = actors.get(header);
    if (!identity) throw new UnauthorizedException("private-fixture-marker");
    return identity;
  };
  await app.listen(0, "127.0.0.1"); url = await app.getUrl();
});
after(async () => {
  await app?.close(); await admin?.end();
  for (const [key, value] of Object.entries(previous)) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
});
beforeEach(async () => {
  actors = new Map(); accounts = {};
  for (const header of [leader, coLeader, member, rider, other]) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id; accounts[header] = id;
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(header, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)", [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = (await app.get(CommunityCreationService).create(leader, "Dhaka Night Riders")).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader'), ($1, $3, 'Member')",
    [community, accounts[coLeader], accounts[member]]);
});
afterEach(async () => {
  const ids = Object.values(accounts);
  const communities = (await admin.query("SELECT id FROM communities WHERE created_by = ANY($1::uuid[])", [ids])).rows.map((row) => row.id);
  await admin.query("DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM communities WHERE id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [ids]);
});
function request(target, method = "GET", body, actor = rider) {
  return fetch(url + target, { method, headers: { Authorization: actor, ...(body === undefined ? {} : { "Content-Type": "application/json" }) },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
}
async function checked(response, path, status = 200, method = "get") {
  assert.equal(response.status, status);
  const value = await assertDocumentedResponse(response, path, method);
  assert.ok(!JSON.stringify(value).includes("private-fixture-marker"));
  return value;
}
const discover = async (actor = rider, query = "") => checked(await request(`/v1/discover/communities${query}`, "GET", undefined, actor), "/v1/discover/communities");
const join = async (actor = rider, communityId = community, status = 200) =>
  checked(await request(`/v1/communities/${communityId}/join`, "POST", undefined, actor), "/v1/communities/{communityId}/join", status, "post");
const setVisibility = async (visibility, actor = leader, status = 200, communityId = community) =>
  checked(await request(`/v1/communities/${communityId}/visibility`, "PUT", { visibility }, actor), "/v1/communities/{communityId}/visibility", status, "put");
const mine = async (actor) => checked(await request("/v1/me/communities", "GET", undefined, actor), "/v1/me/communities");
const listed = (page) => page.communities.filter((value) => value.id === community);

test("communities start private, unlisted and closed to joining", async () => {
  assert.equal((await mine(leader)).communities.find((value) => value.id === community).visibility, "private");
  assert.deepEqual(listed(await discover()), []);
  await join(rider, community, 404);
  // A private community answers exactly like one that does not exist.
  await join(rider, randomUUID(), 404);
  assert.equal((await admin.query("SELECT COUNT(*)::int AS n FROM community_memberships WHERE community_id = $1", [community])).rows[0].n, 3);
});

test("only a Leader opens a community; any active rider then finds it and joins as a Member", async () => {
  await setVisibility("public", coLeader, 403);
  await setVisibility("public", member, 403);
  await setVisibility("public", rider, 403);
  assert.deepEqual(await setVisibility("public"), { id: community, visibility: "public" });
  for (const actor of [leader, coLeader, member]) assert.equal((await mine(actor)).communities.find((value) => value.id === community).visibility, "public");
  await admin.query("UPDATE communities SET description = 'Friday night rides.' WHERE id = $1", [community]);
  assert.deepEqual(listed(await discover()), [{ id: community, name: "Dhaka Night Riders", description: "Friday night rides.", memberCount: 3 }]);
  // Members do not see their own community on Discover.
  for (const actor of [leader, coLeader, member]) assert.deepEqual(listed(await discover(actor)), []);
  const joined = await join();
  assert.deepEqual(joined, { id: community, name: "Dhaka Night Riders", role: "Member", memberCount: 4, description: "Friday night rides.", visibility: "public" });
  assert.deepEqual(listed(await discover()), []);
  assert.deepEqual((await mine(rider)).communities.map((value) => value.id), [community]);
  // The new Member reads the community's rides and members as any member does.
  assert.equal((await request(`/v1/communities/${community}/rides`)).status, 200);
  assert.equal((await request(`/v1/communities/${community}/members`)).status, 200);
  // Joining again, or a Leader "joining", keeps the role.
  assert.equal((await join()).role, "Member");
  assert.equal((await join(leader)).role, "Leader");
  assert.equal((await admin.query("SELECT COUNT(*)::int AS n FROM community_memberships WHERE community_id = $1", [community])).rows[0].n, 4);
});

test("making a community private again hides it and closes joining but keeps every member", async () => {
  await setVisibility("public");
  await join();
  assert.deepEqual(await setVisibility("private"), { id: community, visibility: "private" });
  assert.deepEqual(listed(await discover(other)), []);
  await join(other, community, 404);
  // A member who joined while it was public stays, and joining again still returns their membership.
  assert.equal((await join(rider)).visibility, "private");
  assert.ok((await mine(rider)).communities.some((value) => value.id === community));
});

test("archived communities and inactive riders are neither listed nor joined", async () => {
  await setVisibility("public");
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[member]]);
  assert.equal(listed(await discover())[0].memberCount, 2);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[other]]);
  assert.notEqual((await request("/v1/discover/communities", "GET", undefined, other)).status, 200);
  assert.notEqual((await request(`/v1/communities/${community}/join`, "POST", undefined, other)).status, 200);
  await admin.query("UPDATE communities SET archived_at = clock_timestamp() WHERE id = $1", [community]);
  assert.deepEqual(listed(await discover()), []);
  await join(rider, community, 404);
  await setVisibility("private", leader, 403);
});

test("search matches part of a name ignoring case, treats % and _ literally, and pages without repeats", async () => {
  await setVisibility("public");
  const names = ["Chittagong Hill Riders", "100% Cyclists", "Sylhet_Tea_Trail"];
  const ids = {};
  for (const name of names) {
    ids[name] = (await app.get(CommunityCreationService).create(other, name)).id;
    await admin.query("UPDATE communities SET visibility = 'public' WHERE id = $1", [ids[name]]);
  }
  const found = async (q) => (await discover(rider, `?q=${encodeURIComponent(q)}`)).communities.map((value) => value.name).filter((name) =>
    [...names, "Dhaka Night Riders"].includes(name)).sort();
  assert.deepEqual(await found("riders"), ["Chittagong Hill Riders", "Dhaka Night Riders"]);
  assert.deepEqual(await found("  NIGHT "), ["Dhaka Night Riders"]);
  assert.deepEqual(await found("%"), ["100% Cyclists"]);
  assert.deepEqual(await found("_"), ["Sylhet_Tea_Trail"]);
  assert.deepEqual(await found("x"), []);
  assert.equal((await request(`/v1/discover/communities?q=${encodeURIComponent("a\nb")}`)).status, 400);
  // More than two pages of public communities.
  await admin.query(`INSERT INTO communities (name, created_by, visibility)
    SELECT 'Paging fixture ' || n, $1, 'public' FROM generate_series(1, $2::int) n`, [accounts[other], discoverPageSize * 2 + 1]);
  const seen = [];
  let cursor;
  do {
    const page = await discover(rider, `?q=Paging%20fixture${cursor ? `&after=${cursor}` : ""}`);
    assert.ok(page.communities.length <= discoverPageSize);
    seen.push(...page.communities.map((value) => value.id));
    cursor = page.nextCursor ?? undefined;
  } while (cursor);
  assert.equal(seen.length, discoverPageSize * 2 + 1);
  // These fixtures have no members, so the count is 0, as for a community whose members' accounts are all deactivated.
  assert.equal((await discover(rider, "?q=Paging%20fixture%201")).communities[0].memberCount, 0);
  assert.equal(new Set(seen).size, seen.length);
});

test("joins racing each other and a Leader closing the community leave one consistent membership", async () => {
  await setVisibility("public");
  const results = await Promise.all([0, 1, 2, 3].map(() => request(`/v1/communities/${community}/join`, "POST")));
  assert.deepEqual(results.map((response) => response.status), [200, 200, 200, 200]);
  assert.equal((await admin.query("SELECT COUNT(*)::int AS n FROM community_memberships WHERE community_id = $1 AND account_id = $2",
    [community, accounts[rider]])).rows[0].n, 1);
  const [joined, closed] = await Promise.all([request(`/v1/communities/${community}/join`, "POST", undefined, other),
    request(`/v1/communities/${community}/visibility`, "PUT", { visibility: "private" }, leader)]);
  assert.equal(closed.status, 200);
  const isMember = (await admin.query("SELECT 1 FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[other]])).rowCount === 1;
  assert.equal(joined.status, isMember ? 200 : 404);
});

test("the database keeps visibility to its two values, and the rollback waits until every community is private", async () => {
  await assert.rejects(admin.query("UPDATE communities SET visibility = 'open' WHERE id = $1", [community]), (error) => error.code === "23514");
  await assert.rejects(admin.query("UPDATE communities SET visibility = NULL WHERE id = $1", [community]), (error) => error.code === "23502");
  const down = sql(migration.down);
  const up = sql(migration.up);
  await admin.query("BEGIN");
  try {
    await admin.query("UPDATE communities SET visibility = 'private'");
    await admin.query(down);
    assert.equal((await admin.query("SELECT 1 FROM information_schema.columns WHERE table_name = 'communities' AND column_name = 'visibility'")).rowCount, 0);
    await admin.query(up);
    assert.equal((await admin.query("SELECT visibility FROM communities WHERE id = $1", [community])).rows[0].visibility, "private");
  } finally { await admin.query("ROLLBACK"); }
  await setVisibility("public");
  await admin.query("BEGIN");
  try { await assert.rejects(admin.query(down), /Community visibility rollback requires every community to be private/); }
  finally { await admin.query("ROLLBACK"); }
});
