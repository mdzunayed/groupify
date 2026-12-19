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
const { announcementPageSize } = require("../dist/communities/community-announcements.service.js");
const migration = require("../migrations/1796150400000_community_announcements.cjs");
const leader = "Bearer announce-leader", coLeader = "Bearer announce-co-leader", member = "Bearer announce-member", outsider = "Bearer announce-outsider";
const path = "/v1/communities/{communityId}/announcements";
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
  for (const header of [leader, coLeader, member, outsider]) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id; accounts[header] = id;
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(header, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)", [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = (await app.get(CommunityCreationService).create(leader, "Announcement fixture")).id;
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader'), ($1, $3, 'Member')",
    [community, accounts[coLeader], accounts[member]]);
  await admin.query("INSERT INTO rider_profiles (account_id, display_name, rider_type) VALUES ($1, 'Rahim', 'motorcycle'), ($2, 'Karim', 'bicycle')",
    [accounts[leader], accounts[coLeader]]);
});
afterEach(async () => {
  const ids = Object.values(accounts);
  const communities = (await admin.query("SELECT id FROM communities WHERE created_by = ANY($1::uuid[])", [ids])).rows.map((row) => row.id);
  await admin.query("DELETE FROM community_announcements WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM communities WHERE id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM rider_profiles WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [ids]);
});
function request(target, method = "GET", body, actor = leader, headers = {}) {
  return fetch(url + target, { method, headers: { Authorization: actor, ...(body === undefined ? {} : { "Content-Type": "application/json" }), ...headers },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
}
async function checked(response, status = 200, method = "get") {
  assert.equal(response.status, status);
  const value = await assertDocumentedResponse(response, path, method);
  assert.ok(!JSON.stringify(value).includes("private-fixture-marker"));
  return value;
}
const post = (body, actor = leader, communityId = community) => request(`/v1/communities/${communityId}/announcements`, "POST", body, actor);
const list = (actor = member, after, communityId = community) =>
  request(`/v1/communities/${communityId}/announcements${after === undefined ? "" : `?after=${after}`}`, "GET", undefined, actor);

test("leaders and co-leaders post announcements that every member reads, newest first", async () => {
  assert.deepEqual(await checked(await list()), { announcements: [], nextCursor: null });
  const first = await checked(await post({ requestKey: randomUUID(), title: "  Hilltop Sunrise Ride ", body: "Sunday at 6.\r\nMeet at the fuel station." }), 201, "post");
  assert.deepEqual({ title: first.title, body: first.body, author: first.author },
    { title: "Hilltop Sunrise Ride", body: "Sunday at 6.\nMeet at the fuel station.", author: { accountId: accounts[leader], displayName: "Rahim", role: "Leader" } });
  const second = await checked(await post({ requestKey: randomUUID(), title: "Rain plan", body: "If it rains we ride on Monday." }, coLeader), 201, "post");
  assert.deepEqual(second.author, { accountId: accounts[coLeader], displayName: "Karim", role: "Co-leader" });
  for (const actor of [leader, coLeader, member]) {
    assert.deepEqual((await checked(await list(actor))).announcements.map((value) => value.id), [second.id, first.id]);
  }
  // Members read but do not post; outsiders do neither.
  await checked(await post({ requestKey: randomUUID(), title: "Mine", body: "Hello" }, member), 403, "post");
  await checked(await post({ requestKey: randomUUID(), title: "Mine", body: "Hello" }, outsider), 403, "post");
  await checked(await list(outsider), 403);
  await checked(await post({ requestKey: randomUUID(), title: "", body: "Hello" }), 400, "post");
  await checked(await post({ requestKey: randomUUID(), title: "Hi", body: "x".repeat(1001) }), 400, "post");
  // Announcements stay in their own community.
  const other = (await app.get(CommunityCreationService).create(member, "Other fixture")).id;
  assert.deepEqual(await checked(await list(member, undefined, other)), { announcements: [], nextCursor: null });
  assert.deepEqual(await checked(await list(member, first.id, other)), { announcements: [], nextCursor: null });
});

test("a retried post returns the first announcement, and a reused key with other text conflicts", async () => {
  const requestKey = randomUUID();
  const body = { requestKey, title: "Meetup", body: "Gate 2 at 7." };
  const results = await Promise.all([0, 1, 2].map(() => post(body)));
  const values = await Promise.all(results.map((response) => checked(response, 201, "post")));
  assert.equal(new Set(values.map((value) => value.id)).size, 1);
  assert.deepEqual(await checked(await post({ ...body, requestKey: requestKey.toUpperCase() }), 201, "post"), values[0]);
  await checked(await post({ ...body, body: "Gate 3 at 7." }), 409, "post");
  // The same key from another author, or in another community, is a separate post.
  assert.notEqual((await checked(await post(body, coLeader), 201, "post")).id, values[0].id);
  assert.equal((await checked(await list())).announcements.length, 2);
});

test("pages hold twenty announcements without repeats, and former authors are not named", async () => {
  // Tied creation times still page by id.
  await admin.query(`INSERT INTO community_announcements (community_id, author_account_id, request_key, title, body, created_at)
    SELECT $1, $2, gen_random_uuid(), 'Notice ' || n, 'Body', '2026-12-19T04:00:00Z' FROM generate_series(1, $3::int) n`,
  [community, accounts[coLeader], announcementPageSize * 2 + 1]);
  const seen = [];
  let cursor;
  do {
    const page = await checked(await list(member, cursor));
    assert.ok(page.announcements.length <= announcementPageSize);
    seen.push(...page.announcements.map((value) => value.id));
    cursor = page.nextCursor ?? undefined;
  } while (cursor);
  assert.equal(seen.length, announcementPageSize * 2 + 1);
  assert.equal(new Set(seen).size, seen.length);
  // A co-leader who leaves the community, or whose account is deactivated, is no longer named on their announcements.
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[coLeader]]);
  const page = await checked(await list());
  assert.ok(page.announcements.every((value) => value.author.displayName === null && value.author.role === null));
  await checked(await post({ requestKey: randomUUID(), title: "Gone", body: "Hello" }, coLeader), 403, "post");
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[leader]]);
  await checked(await list(), 200);
});

test("the database keeps announcement sizes, and the rollback keeps communities' announcements", async () => {
  const insert = (title, body) => admin.query(`INSERT INTO community_announcements (community_id, author_account_id, request_key, title, body)
    VALUES ($1, $2, gen_random_uuid(), $3, $4)`, [community, accounts[leader], title, body]);
  for (const [title, body] of [["", "Body"], ["x".repeat(81), "Body"], ["Title", ""], ["Title", "x".repeat(1001)]]) {
    await assert.rejects(insert(title, body), (error) => error.code === "23514");
  }
  const down = sql(migration.down);
  await admin.query("BEGIN");
  try {
    await admin.query("DELETE FROM community_announcements");
    await admin.query(down);
    assert.equal((await admin.query("SELECT to_regclass('community_announcements') AS name")).rows[0].name, null);
  } finally { await admin.query("ROLLBACK"); }
  await insert("Title", "Body");
  await admin.query("BEGIN");
  try { await assert.rejects(admin.query(down), /Community announcement rollback requires no announcements/); }
  finally { await admin.query("ROLLBACK"); }
});
