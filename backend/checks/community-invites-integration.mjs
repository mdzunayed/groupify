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
const migration = require("../migrations/1796150400000_community_invites.cjs");
const actorNames = ["leader", "coleader", "member", "rider", "other"];
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app;
let url;
let admin;
let actors;
let accounts;
let communityId;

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
  // Upstream identity alone is mocked; HTTP, account state, membership grants, SQL locks and constraints remain real.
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
  for (const [key, value] of Object.entries(previous)) {
    if (value === undefined) delete process.env[key]; else process.env[key] = value;
  }
});
beforeEach(async () => {
  actors = new Map(); accounts = {};
  for (const name of actorNames) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id;
    accounts[name] = id;
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(`Bearer ${name}`, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)",
      [id, identity.provider, identity.issuer, identity.subject]);
  }
  communityId = (await admin.query("INSERT INTO communities (name, created_by) VALUES ('Sunday Riders', $1) RETURNING id", [accounts.leader])).rows[0].id;
  await admin.query(`INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Leader'), ($1, $3, 'Co-leader'), ($1, $4, 'Member')`,
    [communityId, accounts.leader, accounts.coleader, accounts.member]);
});
afterEach(async () => {
  const ids = Object.values(accounts);
  await admin.query("DELETE FROM community_invites WHERE community_id IN (SELECT id FROM communities WHERE created_by = ANY($1::uuid[]))", [ids]);
  await admin.query("DELETE FROM community_memberships WHERE community_id IN (SELECT id FROM communities WHERE created_by = ANY($1::uuid[]))", [ids]);
  await admin.query("DELETE FROM communities WHERE created_by = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [ids]);
});

const invitePath = "/v1/communities/{communityId}/invite";
function invite(actor, method = "GET", community = communityId) {
  return fetch(`${url}/v1/communities/${community}/invite`, { method, headers: { Authorization: `Bearer ${actor}` } });
}
function join(actor, code) {
  return fetch(`${url}/v1/invites/join`, { method: "POST", headers: { Authorization: `Bearer ${actor}`, "Content-Type": "application/json" },
    body: JSON.stringify({ code }) });
}
async function made(actor = "leader") {
  const response = await invite(actor, "POST");
  assert.equal(response.status, 201);
  return assertDocumentedResponse(response, invitePath, "post");
}
async function joined(response, status = 200) {
  assert.equal(response.status, status);
  return assertDocumentedResponse(response, "/v1/invites/join", "post");
}
async function role(account) {
  return (await admin.query("SELECT role FROM community_memberships WHERE community_id = $1 AND account_id = $2", [communityId, account])).rows[0]?.role;
}

test("a Leader's code adds a rider as a Member; entering it again changes nothing", async () => {
  const code = await made();
  assert.match(code.code, /^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$/);
  const days = (Date.parse(code.expiresAt) - Date.now()) / 86_400_000;
  assert.ok(days > 6.99 && days <= 7, `expires in seven days, not ${days}`);
  const read = await invite("coleader");
  assert.deepEqual(await assertDocumentedResponse(read, invitePath), { invite: code });
  const typed = `${code.code.slice(0, 4).toLowerCase()}-${code.code.slice(4)}`;
  assert.deepEqual(await joined(await join("rider", typed)), { id: communityId, name: "Sunday Riders", role: "Member", alreadyMember: false });
  assert.equal(await role(accounts.rider), "Member");
  assert.deepEqual(await joined(await join("rider", code.code)), { id: communityId, name: "Sunday Riders", role: "Member", alreadyMember: true });
  assert.deepEqual(await joined(await join("coleader", code.code)), { id: communityId, name: "Sunday Riders", role: "Co-leader", alreadyMember: true });
  assert.equal((await admin.query("SELECT count(*)::int AS n FROM community_memberships WHERE community_id = $1", [communityId])).rows[0].n, 4);
  // The new member sees the community in their own list.
  const mine = await fetch(`${url}/v1/me/communities`, { headers: { Authorization: "Bearer rider" } });
  assert.deepEqual((await mine.json()).communities.map((community) => community.id), [communityId]);
});

test("Co-leaders manage codes too; Members and outsiders cannot", async () => {
  await made("coleader");
  for (const actor of ["member", "rider"]) {
    for (const method of ["GET", "POST", "DELETE"]) {
      const response = await invite(actor, method);
      assert.equal(response.status, 403, `${actor} ${method}`);
      await assertDocumentedResponse(response, invitePath, method.toLowerCase());
    }
  }
  const missing = await fetch(`${url}/v1/communities/${communityId}/invite`, { method: "POST" });
  assert.equal(missing.status, 401);
});

test("a new code turns off the old one; turning it off leaves no code and keeps members", async () => {
  const first = await made();
  await joined(await join("rider", first.code));
  const second = await made("coleader");
  assert.notEqual(second.code, first.code);
  await joined(await join("other", first.code), 404);
  await joined(await join("other", second.code));
  assert.equal((await admin.query("SELECT count(*)::int AS n FROM community_invites WHERE community_id = $1 AND revoked_at IS NULL", [communityId])).rows[0].n, 1);
  const off = await invite("leader", "DELETE");
  assert.equal(off.status, 204);
  assert.deepEqual(await assertDocumentedResponse(await invite("leader"), invitePath), { invite: null });
  // A turned-off code is refused like an unknown one, even for a rider who is already a member.
  await joined(await join("member", second.code), 404);
  assert.equal(await role(accounts.rider), "Member");
  assert.equal(await role(accounts.other), "Member");
  // Turning off when there is no code is fine.
  assert.equal((await invite("leader", "DELETE")).status, 204);
});

test("expired codes, unknown codes and closed communities all give the same 404", async () => {
  const code = await made();
  await admin.query(`UPDATE community_invites SET created_at = clock_timestamp() - interval '8 days',
    expires_at = clock_timestamp() - interval '1 day' WHERE code = $1`, [code.code]);
  assert.deepEqual(await assertDocumentedResponse(await invite("leader"), invitePath), { invite: null });
  const expired = await joined(await join("rider", code.code), 404);
  const unknown = await joined(await join("rider", "22222222"), 404);
  assert.equal(expired.message, unknown.message);
  const fresh = await made();
  await admin.query("UPDATE communities SET archived_at = clock_timestamp() WHERE id = $1", [communityId]);
  const archived = await joined(await join("rider", fresh.code), 404);
  assert.equal(archived.message, unknown.message);
  assert.equal(await role(accounts.rider), undefined);
});

test("riders joining at the same moment each get one membership", async () => {
  const code = await made();
  const results = await Promise.all([join("rider", code.code), join("rider", code.code), join("other", code.code), join("other", code.code)]);
  const bodies = await Promise.all(results.map((response) => joined(response)));
  for (const name of ["rider", "other"]) {
    const answers = bodies.filter((_, index) => index < 2 === (name === "rider"));
    assert.deepEqual(answers.map((body) => body.alreadyMember).sort(), [false, true]);
    assert.equal((await admin.query("SELECT count(*)::int AS n FROM community_memberships WHERE community_id = $1 AND account_id = $2",
      [communityId, accounts[name]])).rows[0].n, 1);
  }
  // Two codes made at the same moment leave one live code.
  await Promise.all([invite("leader", "POST"), invite("coleader", "POST"), invite("leader", "POST")]);
  assert.equal((await admin.query("SELECT count(*)::int AS n FROM community_invites WHERE community_id = $1 AND revoked_at IS NULL", [communityId])).rows[0].n, 1);
});

test("an account that keeps guessing is asked to wait", async () => {
  for (let i = 0; i < 10; i += 1) await joined(await join("other", "22222222"), 404);
  const limited = await join("other", "22222222");
  assert.equal(limited.status, 429);
  await assertDocumentedResponse(limited, "/v1/invites/join", "post");
  // Other accounts are not affected.
  await joined(await join("rider", "22222222"), 404);
});

test("the database keeps codes readable and one live per community, and the rollback keeps codes", async () => {
  const insert = (code, community = communityId) => admin.query(`INSERT INTO community_invites (code, community_id, created_by, expires_at)
    VALUES ($1, $2, $3, clock_timestamp() + interval '1 day')`, [code, community, accounts.leader]);
  for (const code of ["2222222", "222222222", "2222222O", "2222222a"]) await assert.rejects(insert(code), (error) => error.code === "23514");
  await assert.rejects(admin.query(`INSERT INTO community_invites (code, community_id, created_by, expires_at)
    VALUES ('22222222', $1, $2, clock_timestamp() - interval '1 day')`, [communityId, accounts.leader]), (error) => error.code === "23514");
  await insert("22222222");
  await assert.rejects(insert("33333333"), (error) => error.code === "23505");
  const down = sql(migration.down);
  await admin.query("BEGIN");
  try { await assert.rejects(admin.query(down), /Community invite rollback requires no invite codes/); }
  finally { await admin.query("ROLLBACK"); }
  // With no codes the rollback drops the table; it is undone here so later checks keep it.
  await admin.query("BEGIN");
  try {
    await admin.query("DELETE FROM community_invites");
    await admin.query(down);
    assert.equal((await admin.query("SELECT to_regclass('community_invites') AS name")).rows[0].name, null);
  } finally { await admin.query("ROLLBACK"); }
  assert.equal((await admin.query("SELECT count(*)::int AS n FROM community_invites WHERE community_id = $1", [communityId])).rows[0].n, 1);
});
