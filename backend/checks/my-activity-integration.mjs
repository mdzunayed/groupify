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
const { activityPageSize } = require("../dist/rides/my-activity.service.js");
const leader = "Bearer activity-leader", member = "Bearer activity-member";
const path = "/v1/me/activity";
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app, url, admin, actors, accounts, home;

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
  for (const header of [leader, member]) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id; accounts[header] = id;
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(header, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)", [id, identity.provider, identity.issuer, identity.subject]);
  }
  home = await community("Mountain Riders", "Member");
});
afterEach(async () => {
  const ids = Object.values(accounts);
  const communities = (await admin.query("SELECT id FROM communities WHERE created_by = ANY($1::uuid[])", [ids])).rows.map((row) => row.id);
  await admin.query("DELETE FROM community_announcements WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM rides WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM communities WHERE id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [ids]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [ids]);
});

/** A community the leader created; the member joins it with `role`, or not at all when `role` is null. */
async function community(name, role) {
  const id = (await app.get(CommunityCreationService).create(leader, name)).id;
  if (role) await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, $3)", [id, accounts[member], role]);
  return id;
}
async function ride(communityId, title, createdAt) {
  return (await admin.query("INSERT INTO rides (community_id, created_by, mode, title, created_at) VALUES ($1, $2, 'immediate', $3, $4) RETURNING id",
    [communityId, accounts[leader], title, createdAt])).rows[0].id;
}
async function start(rideId, at) {
  await admin.query("UPDATE rides SET state = 'active', started_at = $2, started_by = created_by WHERE id = $1", [rideId, at]);
}
async function end(rideId, at) {
  await admin.query("UPDATE rides SET state = 'completed', ended_at = $2, ended_by = created_by WHERE id = $1", [rideId, at]);
}
async function announce(communityId, title, createdAt) {
  return (await admin.query(`INSERT INTO community_announcements (community_id, author_account_id, request_key, title, body, created_at)
    VALUES ($1, $2, $3, $4, 'Details', $5) RETURNING id`, [communityId, accounts[leader], randomUUID(), title, createdAt])).rows[0].id;
}
async function read(actor = member, after, status = 200) {
  const response = await fetch(`${url}${path}${after === undefined ? "" : `?after=${encodeURIComponent(after)}`}`, { headers: { Authorization: actor } });
  assert.equal(response.status, status);
  const value = await assertDocumentedResponse(response, path);
  assert.ok(!JSON.stringify(value).includes("private-fixture-marker"));
  return value;
}

test("activity lists rides and announcements from every current community, newest first", async () => {
  const other = await community("Other Riders", "Co-leader"), outside = await community("Outside Riders", null);
  const archived = await community("Archived Riders", "Member");
  const sunrise = await ride(home, "Hilltop Sunrise", "2026-12-01T06:00:00Z");
  await start(sunrise, "2026-12-02T06:00:00Z");
  await end(sunrise, "2026-12-02T09:00:00Z");
  const untitled = await ride(other, null, "2026-12-03T06:00:00Z");
  const rain = await announce(home, "Rain plan", "2026-12-04T06:00:00Z");
  await ride(outside, "Not mine", "2026-12-05T06:00:00Z");
  await announce(outside, "Not mine either", "2026-12-05T06:00:00Z");
  await ride(archived, "Archived ride", "2026-12-05T06:00:00Z");
  await admin.query("UPDATE communities SET archived_at = now() WHERE id = $1", [archived]);

  const page = await read();
  assert.equal(page.nextCursor, null);
  assert.deepEqual(page.activity, [
    { id: `announcement-${rain}`, kind: "announcement", occurredAt: "2026-12-04T06:00:00.000Z",
      community: { id: home, name: "Mountain Riders", role: "Member" }, ride: null, announcement: { id: rain, title: "Rain plan" }, mine: false },
    { id: `ride-created-${untitled}`, kind: "ride_created", occurredAt: "2026-12-03T06:00:00.000Z",
      community: { id: other, name: "Other Riders", role: "Co-leader" }, ride: { id: untitled, title: null }, announcement: null, mine: false },
    { id: `ride-ended-${sunrise}`, kind: "ride_ended", occurredAt: "2026-12-02T09:00:00.000Z",
      community: { id: home, name: "Mountain Riders", role: "Member" }, ride: { id: sunrise, title: "Hilltop Sunrise" }, announcement: null, mine: false },
    { id: `ride-started-${sunrise}`, kind: "ride_started", occurredAt: "2026-12-02T06:00:00.000Z",
      community: { id: home, name: "Mountain Riders", role: "Member" }, ride: { id: sunrise, title: "Hilltop Sunrise" }, announcement: null, mine: false },
    { id: `ride-created-${sunrise}`, kind: "ride_created", occurredAt: "2026-12-01T06:00:00.000Z",
      community: { id: home, name: "Mountain Riders", role: "Member" }, ride: { id: sunrise, title: "Hilltop Sunrise" }, announcement: null, mine: false },
  ]);
  // The leader sees the outside community too, as a member of it; the archived one adds nothing for anyone. The leader
  // planned, started and ended every ride and posted every announcement, so each one is theirs.
  const leaderPage = await read(leader);
  assert.deepEqual(leaderPage.activity.map((item) => item.community.name),
    ["Outside Riders", "Outside Riders", "Mountain Riders", "Other Riders", "Mountain Riders", "Mountain Riders", "Mountain Riders"]);
  assert.ok(leaderPage.activity.every((item) => item.mine));
  // Whoever starts or ends a ride is the one it belongs to, not whoever planned it.
  const handedOver = await ride(other, "Handed over", "2026-12-06T06:00:00Z");
  await admin.query("UPDATE rides SET state = 'active', started_at = '2026-12-06T07:00:00Z', started_by = $2 WHERE id = $1", [handedOver, accounts[member]]);
  assert.deepEqual((await read()).activity.slice(0, 2).map((item) => [item.id, item.mine]),
    [[`ride-started-${handedOver}`, true], [`ride-created-${handedOver}`, false]]);
  await admin.query("DELETE FROM rides WHERE id = $1", [handedOver]);

  // Leaving a community takes its activity away, and its items stop being cursors.
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [home, accounts[member]]);
  assert.deepEqual((await read()).activity.map((item) => item.id), [`ride-created-${untitled}`]);
  assert.deepEqual((await read(member, `ride-ended-${sunrise}`)).activity, []);

  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[member]]);
  await read(member, undefined, 403);
});

test("activity pages tied items across communities without repeating or skipping one", async () => {
  const other = await community("Other Riders", "Member");
  const at = "2026-12-10T06:00:00Z";
  await admin.query(`INSERT INTO rides (community_id, created_by, mode, created_at)
    SELECT $1, $2, 'immediate', $3::timestamptz FROM generate_series(1, 25)`, [home, accounts[leader], at]);
  for (let i = 0; i < 16; i += 1) await announce(other, `Notice ${i}`, at);
  const seen = [];
  let cursor;
  do {
    const page = await read(member, cursor);
    assert.ok(page.activity.length <= activityPageSize);
    seen.push(...page.activity.map((item) => item.id));
    cursor = page.nextCursor ?? undefined;
  } while (cursor !== undefined);
  assert.equal(seen.length, 41);
  assert.equal(new Set(seen).size, 41);
  assert.deepEqual(seen, [...seen].sort().reverse());

  assert.deepEqual((await read(member, `announcement-${randomUUID()}`)).activity, []);
  await read(member, "announcement-invalid", 400);
});
