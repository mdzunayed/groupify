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
const migration = require("../migrations/1796157600000_community_invitations.cjs");
const leader = "Bearer change-leader", coLeader = "Bearer change-co-leader", member = "Bearer change-member",
  second = "Bearer change-second", rider = "Bearer change-rider";
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
function sql(step) { let value; step({ sql: (text) => { value = text; } }); return value; }
let app, url, admin, actors, accounts, community, activeRide, plannedRide;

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
  for (const header of [leader, coLeader, member, second, rider]) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id; accounts[header] = id;
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(header, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)", [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = (await app.get(CommunityCreationService).create(leader, "Dhaka Night Riders")).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader'), ($1, $3, 'Member'), ($1, $4, 'Member')",
    [community, accounts[coLeader], accounts[member], accounts[second]]);
  activeRide = (await admin.query("INSERT INTO rides(community_id, created_by, mode) VALUES ($1, $2, 'immediate') RETURNING id",
    [community, accounts[leader]])).rows[0].id;
  await admin.query(`UPDATE rides SET state = 'active', started_at = GREATEST(clock_timestamp(), created_at), started_by = $2 WHERE id = $1`,
    [activeRide, accounts[leader]]);
  await admin.query(`INSERT INTO ride_participants(ride_id, account_id, first_joined_at, joined_at)
    SELECT $1, unnest($2::uuid[]), clock_timestamp(), clock_timestamp()`, [activeRide, [accounts[member], accounts[second], accounts[coLeader]]]);
  await admin.query("INSERT INTO ride_location_consents(ride_id, account_id, granted_at) VALUES ($1, $2, clock_timestamp())", [activeRide, accounts[member]]);
  plannedRide = (await admin.query("INSERT INTO rides(community_id, created_by, mode) VALUES ($1, $2, 'immediate') RETURNING id",
    [community, accounts[leader]])).rows[0].id;
  await admin.query("INSERT INTO ride_going(ride_id, account_id) VALUES ($1, $2), ($1, $3)", [plannedRide, accounts[member], accounts[second]]);
});
afterEach(async () => {
  const ids = Object.values(accounts);
  const communities = (await admin.query("SELECT id FROM communities WHERE created_by = ANY($1::uuid[])", [ids])).rows.map((row) => row.id);
  const rides = (await admin.query("SELECT id FROM rides WHERE community_id = ANY($1::uuid[])", [communities])).rows.map((row) => row.id);
  await admin.query("DELETE FROM ride_emergencies WHERE ride_id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM ride_location_consents WHERE ride_id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM ride_going WHERE ride_id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM ride_participants WHERE ride_id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM ride_speaker_slots WHERE ride_id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM rides WHERE id = ANY($1::uuid[])", [rides]);
  await admin.query("DELETE FROM community_invitations WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM communities WHERE id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [ids]);
});
function request(target, method = "GET", actor = rider) {
  return fetch(url + target, { method, headers: { Authorization: actor } });
}
async function checked(response, path, status, method = "get") {
  assert.equal(response.status, status);
  const value = await assertDocumentedResponse(response, path, method);
  assert.ok(!JSON.stringify(value ?? null).includes("private-fixture-marker"));
  return value;
}
const leave = async (actor, status = 204) =>
  checked(await request(`/v1/communities/${community}/leave`, "POST", actor), "/v1/communities/{communityId}/leave", status, "post");
const remove = async (actor, target, status = 204) => checked(await request(`/v1/communities/${community}/members/${target}`, "DELETE", actor),
  "/v1/communities/{communityId}/members/{accountId}", status, "delete");
const invite = async (actor, status = 201) =>
  checked(await request(`/v1/communities/${community}/invitations`, "POST", actor), "/v1/communities/{communityId}/invitations", status, "post");
const preview = async (code, actor = rider, status = 200) =>
  checked(await request(`/v1/invitations/${encodeURIComponent(code)}`, "GET", actor), "/v1/invitations/{code}", status);
const accept = async (code, actor = rider, status = 200) =>
  checked(await request(`/v1/invitations/${encodeURIComponent(code)}/accept`, "POST", actor), "/v1/invitations/{code}/accept", status, "post");
const role = async (header) => (await admin.query("SELECT role FROM community_memberships WHERE community_id = $1 AND account_id = $2",
  [community, accounts[header]])).rows[0]?.role ?? null;

test("a Member leaves: off the active ride, out of going, sharing revoked, and out of the community", async () => {
  await leave(member);
  assert.equal(await role(member), null);
  const participant = (await admin.query("SELECT left_at FROM ride_participants WHERE ride_id = $1 AND account_id = $2", [activeRide, accounts[member]])).rows[0];
  assert.notEqual(participant.left_at, null);
  assert.equal((await admin.query("SELECT COUNT(*)::int AS n FROM ride_going WHERE ride_id = $1 AND account_id = $2", [plannedRide, accounts[member]])).rows[0].n, 0);
  assert.notEqual((await admin.query("SELECT revoked_at FROM ride_location_consents WHERE ride_id = $1 AND account_id = $2",
    [activeRide, accounts[member]])).rows[0].revoked_at, null);
  // Others stay as they were.
  assert.equal(await role(second), "Member");
  assert.equal((await admin.query("SELECT COUNT(*)::int AS n FROM ride_going WHERE ride_id = $1", [plannedRide])).rows[0].n, 1);
  // Gone means gone: the community's routes now refuse them, and leaving again is the same refusal.
  await checked(await request(`/v1/communities/${community}/members`, "GET", member), "/v1/communities/{communityId}/members", 403);
  await leave(member, 403);
});

test("a Leader cannot leave, and a rider with an open SOS stays until it is resolved", async () => {
  await leave(leader, 409);
  assert.equal(await role(leader), "Leader");
  await admin.query("INSERT INTO ride_emergencies(ride_id, triggered_by, request_key) VALUES ($1, $2, $3)", [activeRide, accounts[member], randomUUID()]);
  await leave(member, 409);
  await remove(leader, accounts[member], 409);
  assert.equal(await role(member), "Member");
  await admin.query("UPDATE ride_emergencies SET resolved_by = $2, resolved_at = clock_timestamp() WHERE ride_id = $1", [activeRide, accounts[leader]]);
  await leave(member);
  await leave(rider, 403);
});

test("a Leader removes a Co-leader or Member; a Co-leader removes only Members; Members remove no one", async () => {
  await remove(member, accounts[second], 403);
  await remove(coLeader, accounts[leader], 403);
  await remove(leader, accounts[leader], 400);
  await remove(coLeader, accounts[member]);
  assert.equal(await role(member), null);
  assert.notEqual((await admin.query("SELECT left_at FROM ride_participants WHERE ride_id = $1 AND account_id = $2", [activeRide, accounts[member]])).rows[0].left_at, null);
  await remove(coLeader, accounts[member], 404);
  await remove(leader, randomUUID(), 404);
  await remove(leader, accounts[coLeader]);
  assert.equal(await role(coLeader), null);
  await remove(rider, accounts[second], 403);
});

test("an invite code joins a private community as a Member, and the code is kept only as a digest", async () => {
  await invite(member, 403);
  await invite(rider, 403);
  const made = await invite(coLeader);
  const expires = new Date(made.expiresAt).getTime() - Date.now();
  assert.ok(expires > 6.9 * 86400000 && expires <= 7 * 86400000);
  const stored = (await admin.query("SELECT code_digest, created_by FROM community_invitations WHERE community_id = $1", [community])).rows;
  assert.equal(stored.length, 1);
  assert.equal(stored[0].created_by, accounts[coLeader]);
  assert.ok(!stored[0].code_digest.toString("utf8").includes(made.code.replace(/-/g, "")));
  const seen = await preview(made.code.toLowerCase().replace(/-/g, " "));
  assert.deepEqual({ ...seen, expiresAt: undefined }, { communityId: community, name: "Dhaka Night Riders", description: null, memberCount: 4,
    expiresAt: undefined, joined: false });
  const joined = await accept(made.code);
  assert.equal(joined.role, "Member");
  assert.equal(joined.visibility, "private");
  assert.equal(joined.memberCount, 5);
  assert.equal((await preview(made.code)).joined, true);
  // Accepting again, or as an existing Co-leader, keeps the role.
  assert.equal((await accept(made.code)).role, "Member");
  assert.equal((await accept(made.code, coLeader)).role, "Co-leader");
});

test("a code stops working when it expires, the community is archived, or its maker loses the role", async () => {
  await accept("0000-0000-0000-0000", rider, 404);
  await accept("not a code", rider, 400);
  const expired = await invite(leader);
  await admin.query("UPDATE community_invitations SET created_at = created_at - interval '8 days', expires_at = expires_at - interval '8 days' WHERE community_id = $1",
    [community]);
  await preview(expired.code, rider, 404);
  await accept(expired.code, rider, 404);
  const demoted = await invite(coLeader);
  await admin.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2", [community, accounts[coLeader]]);
  await accept(demoted.code, rider, 404);
  await admin.query("UPDATE community_memberships SET role = 'Co-leader' WHERE community_id = $1 AND account_id = $2", [community, accounts[coLeader]]);
  await accept(demoted.code, rider, 200);
  await leave(rider);
  await admin.query("UPDATE communities SET archived_at = clock_timestamp() WHERE id = $1", [community]);
  await accept(demoted.code, rider, 404);
});

test("the invitation migration adds and removes only its table, and keeps working codes", async () => {
  assert.match(sql(migration.up), /CREATE TABLE community_invitations/);
  assert.match(sql(migration.down), /every invitation to have expired/);
  await invite(leader);
  await assert.rejects(admin.query(sql(migration.down)), /every invitation to have expired/);
});
