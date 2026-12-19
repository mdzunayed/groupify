import assert from "node:assert/strict";
import { after, afterEach, before, beforeEach, test } from "node:test";
import { createHash, randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import { UnauthorizedException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";
import pg from "pg";
import { assertDocumentedResponse } from "./api-contract.mjs";
import { leg } from "./polyline.mjs";

const require = createRequire(import.meta.url);
const { AppModule } = require("../dist/app.module.js");
const { DevelopmentIdentityService } = require("../dist/identity/development-identity.service.js");
const { CommunityCreationService } = require("../dist/communities/community-creation.service.js");
const { ActiveRideAuthorizationService } = require("../dist/rides/active-ride-authorization.service.js");
const migration = require("../migrations/1795395600000_ride_workflows.cjs");
const descriptionMigration = require("../migrations/1796136000000_community_description.cjs");
const goingMigration = require("../migrations/1796139600000_ride_going.cjs");
const first = "Bearer workflow-leader", second = "Bearer workflow-co-leader", member = "Bearer workflow-member";
const scope = "/v1/communities/{communityId}/rides";
const eventScope = "/v1/communities/{communityId}/ride-events";
const memberScope = "/v1/communities/{communityId}/members";
const empty = { destination: null, breakpoints: [] };
const plan = { destination: { latitude: 23.8, longitude: 90.4 }, breakpoints: [{ latitude: 23.7, longitude: 90.3 }] };
const previous = { NODE_ENV: process.env.NODE_ENV, GROUPIFY_DEV_WS_ENABLED: process.env.GROUPIFY_DEV_WS_ENABLED };
let app, url, admin, actors, accounts, communities, community;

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
async function fixtureCommunity(actor) {
  const value = await app.get(CommunityCreationService).create(actor, "Workflow fixture");
  communities.push(value.id); return value.id;
}
beforeEach(async () => {
  actors = new Map(); accounts = []; communities = [];
  for (const header of [first, second, member]) {
    const id = (await admin.query("INSERT INTO accounts DEFAULT VALUES RETURNING id")).rows[0].id; accounts.push(id);
    const identity = { provider: "groupify", issuer: "mongodb-local", subject: `user_fixture_${id}`, sessionId: "sess_fixture" };
    actors.set(header, identity);
    await admin.query("INSERT INTO external_identities (account_id, provider, issuer, subject) VALUES ($1, $2, $3, $4)", [id, identity.provider, identity.issuer, identity.subject]);
  }
  community = await fixtureCommunity(first);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Co-leader'), ($1, $3, 'Member')", [community, accounts[1], accounts[2]]);
});
afterEach(async () => {
  communities = (await admin.query("SELECT id FROM communities WHERE created_by = ANY($1::uuid[])", [accounts])).rows.map((row) => row.id);
  await admin.query("DELETE FROM ride_creation_requests WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM ride_participants WHERE ride_id IN (SELECT id FROM rides WHERE community_id = ANY($1::uuid[]))", [communities]);
  await admin.query("DELETE FROM community_creation_requests WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM rides WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM community_memberships WHERE community_id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM communities WHERE id = ANY($1::uuid[])", [communities]);
  await admin.query("DELETE FROM rider_profiles WHERE account_id = ANY($1::uuid[])", [accounts]);
  await admin.query("DELETE FROM external_identities WHERE account_id = ANY($1::uuid[])", [accounts]);
  await admin.query("DELETE FROM accounts WHERE id = ANY($1::uuid[])", [accounts]);
});
function request(path, method = "GET", body, actor = first, headers = {}) {
  return fetch(url + path, { method, headers: { Authorization: actor, ...(body === undefined ? {} : { "Content-Type": "application/json" }), ...headers },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
}
function base(id) { return `/v1/communities/${community}/rides${id ? `/${id}` : ""}`; }
async function checked(response, status, path, method = "get") {
  assert.equal(response.status, status);
  assert.equal(response.headers.get("set-cookie"), null);
  const value = await assertDocumentedResponse(response, path, method);
  assert.ok(!JSON.stringify(value).includes("private-fixture-marker"));
  return value;
}
async function draft(key, input = { mode: "immediate" }, actor = first) {
  return checked(await request(base(), "POST", input, actor, key ? { "Idempotency-Key": key } : {}), 201, scope, "post");
}
async function command(id, action, actor = first) {
  return checked(await request(`${base(id)}/${action}`, "POST", {}, actor), 200, `${scope}/{rideId}/${action}`, "post");
}
async function detail(id, actor = first) { return checked(await request(base(id), "GET", undefined, actor), 200, `${scope}/{rideId}`); }
async function events(after, actor = first, communityId = community) {
  return checked(await request(`/v1/communities/${communityId}/ride-events${after === undefined ? "" : `?after=${after}`}`, "GET", undefined, actor), 200, eventScope);
}
async function profile(accountId, displayName, picture) {
  await admin.query("INSERT INTO rider_profiles (account_id, display_name, rider_type) VALUES ($1, $2, 'motorcycle')", [accountId, displayName]);
  if (!picture) return null;
  const digest = createHash("sha256").update(picture).digest("hex");
  await admin.query("INSERT INTO rider_profile_photos (account_id, png_bytes, digest) VALUES ($1, $2, $3)", [accountId, picture, digest]);
  return digest;
}
function membersOf(communityId, actor = first, query = "") {
  return request(`/v1/communities/${communityId}/members${query}`, "GET", undefined, actor);
}
async function route(id, input, actor = first) {
  return checked(await request(`${base(id)}/route`, input ? "PUT" : "GET", input, actor), 200, `${scope}/{rideId}/route`, input ? "put" : "get");
}

test("current memberships support discovery, route editing, explicit participation and completed history", async () => {
  const mine = await checked(await request("/v1/me/communities", "GET", undefined, member), 200, "/v1/me/communities");
  assert.deepEqual(mine, { communities: [{ id: community, name: "Workflow fixture", role: "Member", memberCount: 3, description: null,
    visibility: "private" }], nextCursor: null });
  const ride = await draft(randomUUID(), { mode: "immediate", title: "Sunday Hills Ride", vehicleType: "motorcycle" });
  assert.equal(ride.title, "Sunday Hills Ride"); assert.equal(ride.vehicleType, "motorcycle");
  const planned = await detail(ride.id, member);
  assert.equal(planned.ride.joined, false); assert.equal(planned.ride.participantCount, 0);
  assert.equal(planned.ride.title, "Sunday Hills Ride"); assert.equal(planned.ride.vehicleType, "motorcycle");
  const listed = await checked(await request(base(), "GET", undefined, member), 200, scope);
  assert.deepEqual(listed.rides.find((entry) => entry.id === ride.id), planned.ride);
  const road = { mode: "motorcycle", legs: [leg(plan.breakpoints[0], plan.destination, 15400)] };
  const saved = await route(ride.id, { expectedRevision: 0, ...plan, destination: { ...plan.destination, name: " Lakeview Point " }, road }, second);
  assert.deepEqual(saved.destination, { ...plan.destination, name: "Lakeview Point" });
  assert.deepEqual(saved.road, road);
  assert.deepEqual(saved.breakpoints, [{ ...plan.breakpoints[0], name: null }]);
  assert.deepEqual(await route(ride.id, undefined, member), saved);
  await command(ride.id, "start");
  assert.equal((await detail(ride.id)).ride.joined, false); assert.equal((await detail(ride.id)).ride.participantCount, 0);
  assert.deepEqual(await command(ride.id, "join", member), { id: ride.id, communityId: community, joined: true, role: "Member" });
  assert.equal((await detail(ride.id, member)).ride.joined, true); assert.equal((await detail(ride.id)).ride.participantCount, 1);
  await command(ride.id, "leave", member);
  assert.equal((await detail(ride.id, member)).ride.joined, false); assert.equal((await detail(ride.id)).ride.participantCount, 0);
  await command(ride.id, "join", member); await command(ride.id, "join");
  assert.equal((await detail(ride.id, member)).ride.participantCount, 2);
  await command(ride.id, "end", second);
  const history = await detail(ride.id, member);
  assert.equal(history.ride.state, "completed"); assert.equal(history.ride.joined, false);
  // Everyone who joined counts once the ride is over, however often they left and came back.
  assert.equal(history.ride.participantCount, 2);
  assert.deepEqual(await route(ride.id, undefined, member), saved);
  const personalHistory = await checked(await request(`${base()}/history`, "GET", undefined, member), 200, `${scope}/history`);
  assert.equal(personalHistory.rides.length, 1);
  assert.deepEqual(personalHistory.rides[0].ride, history.ride);
  assert.deepEqual(personalHistory.rides[0].destination, { ...plan.destination, name: "Lakeview Point" });
  assert.equal(personalHistory.rides[0].breakpointCount, 1);
  assert.equal(personalHistory.rides[0].durationSeconds,
    Math.floor((Date.parse(history.ride.endedAt) - Date.parse(history.ride.startedAt)) / 1000));
});

test("counts leave out riders who left, members who were removed and deactivated accounts until the ride is over", async () => {
  const ride = await draft(); await command(ride.id, "start");
  for (const actor of [first, second, member]) await command(ride.id, "join", actor);
  const count = async () => {
    const { ride: value } = await detail(ride.id);
    const listed = (await checked(await request(base(), "GET"), 200, scope)).rides.find((entry) => entry.id === ride.id);
    assert.equal(listed.participantCount, value.participantCount);
    return value.participantCount;
  };
  const members = async () => (await checked(await request("/v1/me/communities"), 200, "/v1/me/communities")).communities[0].memberCount;
  assert.equal(await count(), 3); assert.equal(await members(), 3);
  await command(ride.id, "leave", member);
  assert.equal(await count(), 2); assert.equal(await members(), 3);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  assert.equal(await count(), 1); assert.equal(await members(), 2);
  await command(ride.id, "join", member);
  assert.equal(await count(), 2);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[2]]);
  assert.equal(await count(), 1); assert.equal(await members(), 1);
  // A draft has no riders yet, and a completed ride counts everyone who joined it.
  assert.equal((await detail((await draft()).id)).ride.participantCount, 0);
  await command(ride.id, "end");
  assert.equal(await count(), 3);
});

test("members see each other's names and pictures by role, without inactive accounts or outsiders", async () => {
  const picture = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
  const digest = await profile(accounts[0], "Rohan M.", picture);
  await profile(accounts[2], "Tania A.");
  const leader = { accountId: accounts[0], displayName: "Rohan M.", role: "Leader", photoDigest: digest };
  const coLeader = { accountId: accounts[1], displayName: null, role: "Co-leader", photoDigest: null };
  const rider = { accountId: accounts[2], displayName: "Tania A.", role: "Member", photoDigest: null };
  assert.deepEqual(await checked(await membersOf(community, member), 200, memberScope), { members: [leader, coLeader, rider], nextCursor: null });
  const photoPath = `${memberScope}/{accountId}/photo`;
  const photo = (account, actor = member, communityId = community) =>
    request(`/v1/communities/${communityId}/members/${account}/photo`, "GET", undefined, actor);
  const shown = await photo(accounts[0]);
  assert.equal(shown.status, 200);
  assert.equal(shown.headers.get("content-type"), "image/png");
  assert.equal(shown.headers.get("cache-control"), "no-store");
  assert.equal(shown.headers.get("etag"), `"photo-${digest}"`);
  assert.deepEqual(Buffer.from(await shown.arrayBuffer()), picture);
  await checked(await photo(accounts[2], first), 404, photoPath);
  await checked(await photo("not-an-account"), 400, photoPath);
  for (const query of ["?after=invalid", `?after=${accounts[0]}&after=${accounts[1]}`, "?role=Leader"]) {
    await checked(await membersOf(community, member, query), 400, memberScope);
  }
  assert.deepEqual(await checked(await membersOf(community, member, `?after=${randomUUID()}`), 200, memberScope), { members: [], nextCursor: null });
  // Another community shows only its own members, and only to them.
  const other = await fixtureCommunity(member);
  assert.deepEqual((await checked(await membersOf(other, member), 200, memberScope)).members, [{ ...rider, role: "Leader" }]);
  await checked(await photo(accounts[0], member, other), 404, photoPath);
  await checked(await membersOf(other, first), 403, memberScope);
  await checked(await photo(accounts[2], first, other), 403, photoPath);
  // An inactive account disappears from the list with its picture, and a removed member sees nothing.
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[0]]);
  assert.deepEqual((await checked(await membersOf(community, member), 200, memberScope)).members, [coLeader, rider]);
  await checked(await photo(accounts[0]), 404, photoPath);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[2]]);
  await checked(await membersOf(community, member), 403, memberScope);
  await checked(await photo(accounts[1]), 403, photoPath);
});

test("member pages hold fifty members each, by role and then account, without repeats", async () => {
  const extra = (await admin.query("INSERT INTO accounts SELECT FROM generate_series(1, 52) RETURNING id")).rows.map((row) => row.id);
  accounts.push(...extra);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) SELECT $1, unnest($2::uuid[]), 'Member'", [community, extra]);
  const firstPage = await checked(await membersOf(community), 200, memberScope);
  assert.equal(firstPage.members.length, 50);
  assert.equal(firstPage.nextCursor, firstPage.members[49].accountId);
  const secondPage = await checked(await membersOf(community, first, `?after=${firstPage.nextCursor}`), 200, memberScope);
  assert.equal(secondPage.nextCursor, null);
  const all = [...firstPage.members, ...secondPage.members];
  const members = [accounts[2], ...extra].sort();
  assert.deepEqual(all.map((entry) => entry.accountId), [accounts[0], accounts[1], ...members]);
  assert.deepEqual(all.slice(0, 3).map((entry) => entry.role), ["Leader", "Co-leader", "Member"]);
});

test("ride participants are named by role and join order, and a finished ride keeps everyone who is still a member", async () => {
  const digest = await profile(accounts[0], "Rohan M.", Buffer.from([137, 80, 78, 71, 13, 10, 26, 10, 4, 5, 6]));
  await profile(accounts[2], "Tania A.");
  const participantsPath = `${scope}/{rideId}/participants`;
  const riders = async (id, actor = first) => checked(await request(`${base(id)}/participants`, "GET", undefined, actor), 200, participantsPath);
  const ride = await draft();
  assert.deepEqual(await riders(ride.id, member), { participants: [], others: 0, plannedBy: { accountId: accounts[0], displayName: "Rohan M.", role: "Leader", photoDigest: digest } });
  await command(ride.id, "start");
  for (const actor of [member, second, first]) await command(ride.id, "join", actor);
  const leader = { accountId: accounts[0], displayName: "Rohan M.", role: "Leader", photoDigest: digest };
  const coLeader = { accountId: accounts[1], displayName: null, role: "Co-leader", photoDigest: null };
  const rider = { accountId: accounts[2], displayName: "Tania A.", role: "Member", photoDigest: null };
  assert.deepEqual(await riders(ride.id, member), { participants: [leader, coLeader, rider], others: 0, plannedBy: leader });
  // The rider who planned a ride is its Ride Leader, shown with their current role.
  const planned = await draft(undefined, { mode: "immediate" }, second);
  assert.deepEqual((await riders(planned.id)).plannedBy, coLeader);
  // Roles are the current community roles; within a role, riders follow the order they first joined.
  await admin.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  const demoted = { ...coLeader, role: "Member" };
  assert.deepEqual(await riders(ride.id), { participants: [leader, rider, demoted], others: 0, plannedBy: leader });
  await command(ride.id, "leave", second);
  assert.deepEqual(await riders(ride.id), { participants: [leader, rider], others: 0, plannedBy: leader });
  assert.equal((await detail(ride.id)).ride.participantCount, 2);
  await command(ride.id, "end");
  assert.deepEqual(await riders(ride.id), { participants: [leader, rider, demoted], others: 0, plannedBy: leader });
  assert.deepEqual((await riders(planned.id)).plannedBy, demoted);
  // Riders who are no longer active members are counted but not named.
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[2]]);
  assert.deepEqual(await riders(ride.id), { participants: [leader, demoted], others: 1, plannedBy: leader });
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  assert.deepEqual(await riders(ride.id), { participants: [leader], others: 2, plannedBy: leader });
  assert.equal((await detail(ride.id)).ride.participantCount, 3);
  // Once the planner is no longer a member, the ride has no Ride Leader to show.
  assert.equal((await riders(planned.id)).plannedBy, null);
  await checked(await request(`${base(ride.id)}/participants?after=${accounts[0]}`), 400, participantsPath);
  await checked(await request(`${base("invalid")}/participants`), 400, participantsPath);
  await checked(await request(`${base(randomUUID())}/participants`), 404, participantsPath);
  await checked(await request(`${base(ride.id)}/participants`, "GET", undefined, second), 403, participantsPath);
  const other = await fixtureCommunity(first);
  await checked(await request(`/v1/communities/${other}/rides/${ride.id}/participants`), 404, participantsPath);
});

test("members say they are going to a planned ride, which counts and lists them until it starts", async () => {
  await profile(accounts[2], "Tania A.");
  const goingPath = `${scope}/{rideId}/going`;
  const answer = async (id, going, actor = member) =>
    checked(await request(`${base(id)}/going`, going ? "PUT" : "DELETE", {}, actor), 200, goingPath, going ? "put" : "delete");
  const riders = async (id) => checked(await request(`${base(id)}/participants`, "GET", undefined, first), 200, `${scope}/{rideId}/participants`);
  const ride = await draft();
  assert.deepEqual(await answer(ride.id, true), { id: ride.id, communityId: community, going: true, participantCount: 1 });
  // Answering twice changes nothing.
  assert.deepEqual(await answer(ride.id, true), { id: ride.id, communityId: community, going: true, participantCount: 1 });
  assert.equal((await answer(ride.id, true, second)).participantCount, 2);
  const mine = await detail(ride.id, member), leaders = await detail(ride.id);
  assert.equal(mine.ride.going, true); assert.equal(mine.ride.participantCount, 2); assert.equal(mine.ride.joined, false);
  assert.equal(leaders.ride.going, false);
  const listed = (await checked(await request(base(), "GET", undefined, member), 200, scope)).rides.find((value) => value.id === ride.id);
  assert.equal(listed.going, true); assert.equal(listed.participantCount, 2);
  // Going riders are listed like participants, by role and then by when they answered.
  assert.deepEqual((await riders(ride.id)).participants.map((value) => [value.accountId, value.displayName]),
    [[accounts[1], null], [accounts[2], "Tania A."]]);
  assert.deepEqual(await answer(ride.id, false, second), { id: ride.id, communityId: community, going: false, participantCount: 1 });
  assert.deepEqual(await answer(ride.id, false, second), { id: ride.id, communityId: community, going: false, participantCount: 1 });
  // Deactivated accounts and riders who left the community are not counted.
  await answer(ride.id, true, second);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[2]]);
  assert.equal((await detail(ride.id)).ride.participantCount, 1);
  await admin.query("UPDATE accounts SET state = 'active' WHERE id = $1", [accounts[2]]);
  // Bad input and other communities change nothing.
  await checked(await request(`${base(ride.id)}/going`, "PUT", { going: true }, member), 400, goingPath, "put");
  await checked(await request(`${base(ride.id)}/going?x=1`, "PUT", {}, member), 400, goingPath, "put");
  await checked(await request(`${base(ride.id)}/going`, "PUT", "{}", member, { "Content-Type": "text/plain" }), 415, goingPath, "put");
  await checked(await request(`${base("invalid")}/going`, "PUT", {}, member), 400, goingPath, "put");
  await checked(await request(`${base(randomUUID())}/going`, "PUT", {}, member), 404, goingPath, "put");
  const other = await fixtureCommunity(first);
  await checked(await request(`/v1/communities/${other}/rides/${ride.id}/going`, "PUT", {}, member), 403, goingPath, "put");
  await checked(await request(`/v1/communities/${other}/rides/${ride.id}/going`, "PUT", {}, first), 404, goingPath, "put");
  assert.equal((await detail(ride.id)).ride.participantCount, 2);
  // The downgrade keeps riders' answers.
  let down; goingMigration.down({ sql: (value) => { down = value; } });
  await admin.query("BEGIN");
  try { await assert.rejects(admin.query(down), (error) => error.code === "P0001"); }
  finally { await admin.query("ROLLBACK"); }
  // Starting the ride clears the answers: riders join it instead, and a started ride takes none.
  await command(ride.id, "start");
  assert.equal((await admin.query("SELECT count(*)::int AS count FROM ride_going WHERE ride_id = $1", [ride.id])).rows[0].count, 0);
  const started = await detail(ride.id, member);
  assert.equal(started.ride.going, false); assert.equal(started.ride.participantCount, 0);
  await checked(await request(`${base(ride.id)}/going`, "PUT", {}, member), 409, goingPath, "put");
  await checked(await request(`${base(ride.id)}/going`, "DELETE", {}, member), 409, goingPath, "delete");
});

test("leaders and co-leaders write the community description that every member reads", async () => {
  const descriptionPath = "/v1/communities/{communityId}/description";
  const describe = (description, actor = first, headers = {}) =>
    request(`/v1/communities/${community}/description`, "PUT", { description }, actor, headers);
  const read = async (actor = member) =>
    (await checked(await request("/v1/me/communities", "GET", undefined, actor), 200, "/v1/me/communities")).communities[0].description;
  assert.equal(await read(), null);
  const text = "  A community for riders who love mountains,\r\nlong rides, and great company.  ";
  assert.deepEqual(await checked(await describe(text), 200, descriptionPath, "put"),
    { id: community, description: "A community for riders who love mountains,\nlong rides, and great company." });
  assert.equal(await read(), "A community for riders who love mountains,\nlong rides, and great company.");
  // Co-leaders may change it; Members may not, and nothing changes when they try.
  await checked(await describe("Cafe\u0301 rides every Friday", second), 200, descriptionPath, "put");
  assert.equal(await read(), "Café rides every Friday");
  await checked(await describe("Mine now", member), 403, descriptionPath, "put");
  // 300 code points fit; more, other control characters, other types and extra fields do not.
  const longest = "\u{1f3cd}".repeat(300);
  await checked(await describe(longest), 200, descriptionPath, "put");
  assert.equal(await read(), longest);
  for (const value of ["x".repeat(301), "tab\there", "bell\u0007", 42, ["text"]]) {
    await checked(await describe(value), 400, descriptionPath, "put");
  }
  await checked(await request(`/v1/communities/${community}/description`, "PUT", { description: "x", name: "y" }), 400, descriptionPath, "put");
  await checked(await request(`/v1/communities/${community}/description?x=1`, "PUT", { description: "x" }), 400, descriptionPath, "put");
  await checked(await describe("x", first, { "Content-Type": "text/plain" }), 415, descriptionPath, "put");
  assert.equal(await read(), longest);
  // The database refuses to drop descriptions it holds; an empty text clears it.
  const down = (() => { let value; descriptionMigration.down({ sql: (text) => { value = text; } }); return value; })();
  await admin.query("BEGIN");
  try {
    await assert.rejects(admin.query(down), (error) => error.code === "P0001" &&
      error.message === "Community description rollback requires communities without descriptions");
  } finally { await admin.query("ROLLBACK"); }
  assert.deepEqual(await checked(await describe("   "), 200, descriptionPath, "put"), { id: community, description: null });
  await checked(await describe(null, second), 200, descriptionPath, "put");
  assert.equal(await read(), null);
  // Outsiders cannot write it.
  const other = await fixtureCommunity(member);
  await checked(await request(`/v1/communities/${other}/description`, "PUT", { description: "x" }, first), 403, descriptionPath, "put");
});

test("participant history excludes unjoined rides, requires current membership and keeps scoped cursors", async () => {
  const joined = await draft(); await command(joined.id, "start"); await command(joined.id, "join", member); await command(joined.id, "end");
  const unjoined = await draft(); await command(unjoined.id, "start"); await command(unjoined.id, "end");
  const historyPath = `${scope}/history`;
  const page = await checked(await request(`${base()}/history`, "GET", undefined, member), 200, historyPath);
  assert.deepEqual(page.rides.map((entry) => entry.ride.id), [joined.id]);
  assert.equal(page.nextCursor, null);
  assert.deepEqual((await checked(await request(`${base()}/history?after=${unjoined.id}`, "GET", undefined, member), 200, historyPath)).rides, []);
  await checked(await request(`${base()}/history?after=invalid`, "GET", undefined, member), 400, historyPath);
  await checked(await request(`${base()}/history?after=${joined.id}&after=${joined.id}`, "GET", undefined, member), 400, historyPath);
  const statsPath = `${historyPath}/stats`;
  const stats = await checked(await request(`${base()}/history/stats`, "GET", undefined, member), 200, statsPath);
  assert.deepEqual(stats, { completedRides: 1, totalDurationSeconds: page.rides[0].durationSeconds, latestRideAt: page.rides[0].ride.endedAt,
    measuredRides: 0, totalDistanceMeters: 0 });
  assert.deepEqual(await checked(await request(`${base()}/history/stats`, "GET", undefined, second), 200, statsPath),
    { completedRides: 0, totalDurationSeconds: 0, latestRideAt: null, measuredRides: 0, totalDistanceMeters: 0 });
  await checked(await request(`${base()}/history/stats?after=${joined.id}`, "GET", undefined, member), 400, statsPath);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[2]]);
  await checked(await request(`${base()}/history`, "GET", undefined, member), 403, historyPath);
  await checked(await request(`${base()}/history/stats`, "GET", undefined, member), 403, statsPath);
});

test("committed creation/start/end changes are visible to members exactly once and membership revocation closes the feed", async () => {
  assert.deepEqual(await events(undefined, member), { events: [], nextCursor: "0", hasMore: false });
  const key = randomUUID(); const ride = await draft(key);
  await command(ride.id, "start"); await command(ride.id, "start");
  await command(ride.id, "end"); await command(ride.id, "end"); await draft(key);
  const page = await events("0", member);
  assert.deepEqual(page.events.map((event) => [event.sequence, event.rideId, event.kind]),
    [["1", ride.id, "created"], ["2", ride.id, "started"], ["3", ride.id, "ended"]]);
  assert.equal(page.nextCursor, "3"); assert.equal(page.hasMore, false);
  assert.deepEqual(await events(page.nextCursor, member), { events: [], nextCursor: "3", hasMore: false });
  assert.deepEqual(await events(undefined, member), { events: [], nextCursor: "3", hasMore: false });
  const other = await fixtureCommunity(member);
  assert.deepEqual(await events("0", member, other), { events: [], nextCursor: "0", hasMore: false });
  for (const cursor of ["-1", "01", "1.0", "9223372036854775808", "private-fixture-marker"]) {
    await checked(await request(`/v1/communities/${community}/ride-events?after=${cursor}`, "GET", undefined, member), 400, eventScope);
  }
  await checked(await request(`/v1/communities/${community}/ride-events?after=0&after=1`, "GET", undefined, member), 400, eventScope);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[2]]);
  await checked(await request(`/v1/communities/${community}/ride-events?after=0`, "GET", undefined, member), 403, eventScope);
});

test("event pages retain commit order across concurrent ride creation and rolled-back writes", async () => {
  const left = new pg.Client({ connectionString: process.env.DATABASE_URL });
  const right = new pg.Client({ connectionString: process.env.DATABASE_URL });
  await Promise.all([left.connect(), right.connect()]);
  try {
    await left.query("BEGIN");
    const firstRide = (await left.query("INSERT INTO rides (community_id, created_by, mode) VALUES ($1, $2, 'immediate') RETURNING id", [community, accounts[0]])).rows[0].id;
    await right.query("BEGIN");
    let finished = false;
    const secondWrite = right.query("INSERT INTO rides (community_id, created_by, mode) VALUES ($1, $2, 'immediate') RETURNING id", [community, accounts[0]])
      .then((value) => { finished = true; return value.rows[0].id; });
    await new Promise((resolve) => setTimeout(resolve, 35));
    assert.equal(finished, false, "The later event must wait for the first transaction's cursor lock");
    await left.query("COMMIT");
    const secondRide = await secondWrite; await right.query("COMMIT");
    assert.deepEqual((await events("0")).events.map((event) => [event.sequence, event.rideId]),
      [["1", firstRide], ["2", secondRide]]);
    await left.query("BEGIN");
    await left.query("INSERT INTO rides (community_id, created_by, mode) VALUES ($1, $2, 'immediate')", [community, accounts[0]]);
    await left.query("ROLLBACK");
    assert.deepEqual(await events("2"), { events: [], nextCursor: "2", hasMore: false });
  } finally {
    await Promise.allSettled([left.query("ROLLBACK"), right.query("ROLLBACK")]);
    await Promise.all([left.end(), right.end()]);
  }
});

test("event pagination drains fifty at a time without duplicate cursors", async () => {
  await admin.query(`INSERT INTO rides (community_id, created_by, mode) SELECT $1, $2, 'immediate' FROM generate_series(1, 57)`, [community, accounts[0]]);
  const firstPage = await events("0", member);
  assert.equal(firstPage.events.length, 50); assert.equal(firstPage.nextCursor, "50"); assert.equal(firstPage.hasMore, true);
  const secondPage = await events(firstPage.nextCursor, member);
  assert.equal(secondPage.events.length, 7); assert.equal(secondPage.nextCursor, "57"); assert.equal(secondPage.hasMore, false);
  assert.equal(new Set([...firstPage.events, ...secondPage.events].map((event) => event.rideId)).size, 57);
});

test("active participant capability closes on leave, completion and membership removal", async () => {
  const access = app.get(ActiveRideAuthorizationService);
  const ride = await draft();
  let entered = 0;
  const use = (actor = member) => access.withParticipant(actor, community, ride.id, async (_client, context) => {
    entered++;
    assert.equal(context.rideId, ride.id); return context.role;
  });
  await assert.rejects(use(), (error) => error.status === 409);
  await command(ride.id, "start");
  await assert.rejects(use(), (error) => error.status === 403);
  await command(ride.id, "join", member);
  assert.equal(await use(), "Member");
  await command(ride.id, "leave", member);
  await assert.rejects(use(), (error) => error.status === 403);
  await command(ride.id, "join", member);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[2]]);
  await assert.rejects(use(), (error) => error.status === 403);
  await command(ride.id, "join", second);
  await command(ride.id, "end");
  await assert.rejects(use(second), (error) => error.status === 409);
  assert.equal(entered, 1);
});

test("idempotent creation serializes matching requests and refuses changed intent after fresh authorization", async () => {
  const key = randomUUID();
  const receipts = await Promise.all(Array.from({ length: 6 }, (_, i) => draft(i % 2 ? key.toUpperCase() : key)));
  assert.ok(receipts.every((receipt) => receipt.id === receipts[0].id));
  assert.equal((await admin.query("SELECT count(*)::int AS count FROM rides WHERE community_id = $1", [community])).rows[0].count, 1);
  const different = { mode: "scheduled", scheduledFor: "2099-01-01T00:00:00.000Z" };
  await checked(await request(base(), "POST", different, first, { "Idempotency-Key": key }), 409, scope, "post");
  for (const changed of [{ mode: "immediate", title: "Renamed" }, { mode: "immediate", vehicleType: "bicycle" }]) {
    await checked(await request(base(), "POST", changed, first, { "Idempotency-Key": key }), 409, scope, "post");
  }
  await command(receipts[0].id, "start");
  assert.deepEqual(await draft(key), receipts[0]);
  assert.equal((await detail(receipts[0].id)).ride.state, "active");
  await admin.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2", [community, accounts[0]]);
  await checked(await request(base(), "POST", { mode: "immediate" }, first, { "Idempotency-Key": key }), 403, scope, "post");
});

test("participation retries preserve join/leave instants and roles always reflect the current community", async () => {
  const ride = await draft();
  await checked(await request(`${base(ride.id)}/join`, "POST", {}, member), 409, `${scope}/{rideId}/join`, "post");
  await command(ride.id, "start");
  await command(ride.id, "join", second);
  const selected = async () => (await admin.query("SELECT * FROM ride_participants WHERE ride_id = $1 AND account_id = $2", [ride.id, accounts[1]])).rows[0];
  const initial = await selected();
  await command(ride.id, "join", second); assert.deepEqual(await selected(), initial);
  await command(ride.id, "leave", second); const left = await selected();
  await command(ride.id, "leave", second); assert.deepEqual(await selected(), left);
  await admin.query("UPDATE community_memberships SET role = 'Member' WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  assert.equal((await command(ride.id, "join", second)).role, "Member");
  const rejoined = await selected(); assert.equal(rejoined.left_at, null); assert.deepEqual(rejoined.first_joined_at, initial.first_joined_at);
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [community, accounts[1]]);
  await checked(await request(`${base(ride.id)}/join`, "POST", {}, second), 403, `${scope}/{rideId}/join`, "post");
  await checked(await request(base(ride.id), "GET", undefined, second), 403, `${scope}/{rideId}`);
});

test("member route writes and cross-community reads fail while selectors and invalid payloads cannot mutate", async () => {
  const ride = await draft();
  await checked(await request(`${base(ride.id)}/route`, "PUT", { expectedRevision: 0, ...plan }, member), 403, `${scope}/{rideId}/route`, "put");
  for (const body of [{ expectedRevision: 0, ...empty, actorId: accounts[1] }, { expectedRevision: 0, destination: { latitude: 91, longitude: 0 }, breakpoints: [] },
    { expectedRevision: 0, destination: null, breakpoints: [{ latitude: 23.7, longitude: 90.3, name: "Hill\nRoad" }] }]) {
    await checked(await request(`${base(ride.id)}/route`, "PUT", body), 400, `${scope}/{rideId}/route`, "put");
  }
  const other = await fixtureCommunity(member);
  await checked(await request(`/v1/communities/${other}/rides/${ride.id}`, "GET", undefined, member), 404, `${scope}/{rideId}`);
  await checked(await request(`/v1/communities/${other}/rides`), 403, scope);
  await command(ride.id, "start");
  for (const action of ["join", "leave"]) {
    await checked(await request(`${base(ride.id)}/${action}`, "POST", { tracking: true }, member), 400, `${scope}/{rideId}/${action}`, "post");
  }
  for (const path of [base() + "?actorId=private-fixture-marker", base() + "?after=bad", base() + `?after=${ride.id}&after=${ride.id}`, "/v1/me/communities?role=Leader"]) {
    await checked(await request(path), 400, path.startsWith("/v1/me") ? "/v1/me/communities" : scope);
  }
  assert.equal((await route(ride.id)).revision, 0);
});

test("route HTTP saves enforce revisions and state while response schemas reject data drift", async () => {
  const ride = await draft();
  const saved = await route(ride.id, { expectedRevision: 0, ...plan });
  await checked(await request(`${base(ride.id)}/route`, "PUT", { expectedRevision: 0, ...empty }), 409, `${scope}/{rideId}/route`, "put");
  await command(ride.id, "start");
  await checked(await request(`${base(ride.id)}/route`, "PUT", { expectedRevision: 1, ...empty }), 409, `${scope}/{rideId}/route`, "put");
  assert.deepEqual(await route(ride.id), saved);
  const headers = { "Content-Type": "application/json", "Cache-Control": "no-store", "X-Request-Id": randomUUID() };
  for (const body of [{ ...saved, privateField: true }, { ...saved, destination: { latitude: 91, longitude: 0, name: null } }, { ...saved, revision: -1 },
    { ...saved, destination: { ...saved.destination, name: "" } }, { ...saved, destination: { ...saved.destination, name: "x".repeat(81) } },
    { ...saved, breakpoints: [{ latitude: 23.7, longitude: 90.3 }] }, { ...saved, road: undefined },
    { ...saved, road: { mode: "drive", legs: [{ distanceMeters: 1, points: "_p~iF~ps|U" }] } },
    { ...saved, road: { mode: "bicycle", legs: [] } }, { ...saved, road: { mode: "bicycle", legs: [{ distanceMeters: -1, points: "_p~iF~ps|U" }] } },
    { ...saved, road: { mode: "bicycle", legs: [{ distanceMeters: 1, points: "_p~iF ~ps|U" }] } }]) {
    await assert.rejects(assertDocumentedResponse(new Response(JSON.stringify(body), { headers }), `${scope}/{rideId}/route`));
  }
});

test("creation and participation commit failures roll back without successful receipts or membership", async () => {
  const key = randomUUID();
  await admin.query(`CREATE FUNCTION fixture_workflow_rejection() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'private-fixture-marker'; END $$;
    CREATE CONSTRAINT TRIGGER fixture_request_rejection AFTER INSERT ON ride_creation_requests DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_workflow_rejection()`);
  try {
    await checked(await request(base(), "POST", { mode: "immediate" }, first, { "Idempotency-Key": key }), 503, scope, "post");
    assert.equal((await admin.query("SELECT count(*)::int AS count FROM rides WHERE community_id = $1", [community])).rows[0].count, 0);
  } finally { await admin.query("DROP TRIGGER fixture_request_rejection ON ride_creation_requests"); }
  const ride = await draft(key); await command(ride.id, "start");
  await admin.query("CREATE CONSTRAINT TRIGGER fixture_join_rejection AFTER INSERT OR UPDATE ON ride_participants DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_workflow_rejection()");
  try {
    await checked(await request(`${base(ride.id)}/join`, "POST", {}, member), 503, `${scope}/{rideId}/join`, "post");
    assert.equal((await detail(ride.id, member)).ride.joined, false);
  } finally { await admin.query("DROP TRIGGER fixture_join_rejection ON ride_participants; DROP FUNCTION fixture_workflow_rejection()"); }
});

test("ride pagination handles tied creation times without repeating or skipping a ride", async () => {
  await admin.query(`INSERT INTO rides (community_id, created_by, mode, created_at)
    SELECT $1, $2, 'immediate', '2026-01-01T00:00:00.123456Z'::timestamptz FROM generate_series(1, 57)`, [community, accounts[0]]);
  const firstPage = await checked(await request(base(), "GET", undefined, member), 200, scope);
  assert.equal(firstPage.rides.length, 50); assert.ok(firstPage.nextCursor);
  const secondPage = await checked(await request(base() + "?after=" + firstPage.nextCursor, "GET", undefined, member), 200, scope);
  assert.equal(secondPage.rides.length, 7); assert.equal(secondPage.nextCursor, null);
  assert.equal(new Set([...firstPage.rides, ...secondPage.rides].map((ride) => ride.id)).size, 57);
  const outsider = await fixtureCommunity(member);
  const other = await checked(await request(`/v1/communities/${outsider}/rides`, "POST", { mode: "immediate" }, member), 201, scope, "post");
  const emptyPage = await checked(await request(base() + "?after=" + other.id), 200, scope);
  assert.deepEqual(emptyPage.rides, []);
});

test("participant history pages by completion time without repeating or skipping tied rides", async () => {
  await admin.query(`WITH added AS (
    INSERT INTO rides (community_id, created_by, mode, state, created_at, started_at, ended_at, started_by, ended_by)
    SELECT $1, $2, 'immediate', 'completed', '2026-01-01T00:00:00Z'::timestamptz,
      '2026-01-01T00:01:00Z'::timestamptz, '2026-01-01T00:02:00Z'::timestamptz, $2, $2
    FROM generate_series(1, 57) RETURNING id, started_at, ended_at
  ) INSERT INTO ride_participants (ride_id, account_id, first_joined_at, joined_at, left_at)
    SELECT id, $3, started_at, started_at, ended_at FROM added`, [community, accounts[0], accounts[2]]);
  const historyPath = `${scope}/history`;
  const firstPage = await checked(await request(`${base()}/history`, "GET", undefined, member), 200, historyPath);
  assert.equal(firstPage.rides.length, 50); assert.ok(firstPage.nextCursor);
  const secondPage = await checked(await request(`${base()}/history?after=${firstPage.nextCursor}`, "GET", undefined, member), 200, historyPath);
  assert.equal(secondPage.rides.length, 7); assert.equal(secondPage.nextCursor, null);
  assert.equal(new Set([...firstPage.rides, ...secondPage.rides].map((entry) => entry.ride.id)).size, 57);
  assert.ok([...firstPage.rides, ...secondPage.rides].every((entry) => entry.durationSeconds === 60));
  assert.deepEqual(await checked(await request(`${base()}/history/stats`, "GET", undefined, member), 200, `${scope}/history/stats`),
    { completedRides: 57, totalDurationSeconds: 3420, latestRideAt: '2026-01-01T00:02:00.000Z', measuredRides: 0, totalDistanceMeters: 0 });
});

test("racing join and end preserves history while completed rides confer no current participation", async () => {
  const ride = await draft(); await command(ride.id, "start");
  const responses = await Promise.all([request(`${base(ride.id)}/join`, "POST", {}, member), request(`${base(ride.id)}/end`, "POST", {})]);
  assert.ok([200, 409].includes(responses[0].status));
  await checked(responses[0], responses[0].status, `${scope}/{rideId}/join`, "post");
  await checked(responses[1], 200, `${scope}/{rideId}/end`, "post");
  const value = await detail(ride.id, member);
  assert.equal(value.ride.state, "completed"); assert.equal(value.ride.joined, false);
  await checked(await request(`${base(ride.id)}/join`, "POST", {}, member), 409, `${scope}/{rideId}/join`, "post");
});

test("workflow downgrade protects populated request receipts and participation history", async () => {
  const ride = await draft(randomUUID()); await command(ride.id, "start"); await command(ride.id, "join", member);
  let down; migration.down({ sql: (value) => { down = value; } });
  await admin.query("BEGIN");
  try { await assert.rejects(admin.query(down), (error) => error.code === "P0001"); }
  finally { await admin.query("ROLLBACK"); }
  assert.equal((await detail(ride.id, member)).ride.joined, true);
});

test("any active account creates one community under concurrent keyed retries with an initial Leader", async () => {
  const key = randomUUID();
  const create = (name, actor = member) => request("/v1/communities", "POST", { name }, actor, { "Idempotency-Key": key });
  const responses = await Promise.all(Array.from({ length: 5 }, (_, i) => create(i % 2 ? "  Cafe\u0301 rides  " : "Café rides")));
  const receipts = [];
  for (const response of responses) receipts.push(await checked(response, 201, "/v1/communities", "post"));
  assert.ok(receipts.every((value) => value.id === receipts[0].id));
  const created = receipts[0];
  const rows = (await admin.query("SELECT account_id, role FROM community_memberships WHERE community_id = $1", [created.id])).rows;
  assert.deepEqual(rows, [{ account_id: accounts[2], role: "Leader" }]);
  await checked(await create("Different name"), 409, "/v1/communities", "post");
  const fresh = await checked(await request(`/v1/communities/${created.id}/rides`, "GET", undefined, member), 200, scope);
  assert.equal(fresh.role, "Leader"); assert.deepEqual(fresh.rides, []);
  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[2]]);
  await checked(await create("Café rides"), 403, "/v1/communities", "post");
});

test("community creation commit rejection rolls back the request receipt, community and membership", async () => {
  const before = (await admin.query("SELECT count(*)::int AS count FROM communities WHERE created_by = $1", [accounts[0]])).rows[0].count;
  await admin.query(`CREATE FUNCTION fixture_community_request_rejection() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'private-fixture-marker'; END $$;
    CREATE CONSTRAINT TRIGGER fixture_community_request_commit AFTER INSERT ON community_creation_requests DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_community_request_rejection()`);
  try {
    await checked(await request("/v1/communities", "POST", { name: "Rejected fixture" }, first, { "Idempotency-Key": randomUUID() }), 503, "/v1/communities", "post");
    assert.equal((await admin.query("SELECT count(*)::int AS count FROM communities WHERE created_by = $1", [accounts[0]])).rows[0].count, before);
    assert.equal((await admin.query("SELECT count(*)::int AS count FROM community_creation_requests WHERE account_id = $1", [accounts[0]])).rows[0].count, 0);
  } finally { await admin.query("DROP TRIGGER fixture_community_request_commit ON community_creation_requests; DROP FUNCTION fixture_community_request_rejection()"); }
});

// Rides across the rider's communities (ADR-080).
async function insertRide(communityId, { state = "draft", createdAt = "2026-01-01T00:00:00Z", scheduledFor = null, startedAt = null,
  endedAt = null } = {}) {
  return (await admin.query(`INSERT INTO rides (community_id, created_by, mode, scheduled_for, state, created_at, started_at, ended_at, started_by, ended_by)
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, CASE WHEN $7::timestamptz IS NULL THEN NULL ELSE $2::uuid END,
      CASE WHEN $8::timestamptz IS NULL THEN NULL ELSE $2::uuid END) RETURNING id`,
  [communityId, accounts[0], scheduledFor ? "scheduled" : "immediate", scheduledFor, state, createdAt, startedAt, endedAt])).rows[0].id;
}
async function joinedBy(rideId, accountId, at, { leftAt = null, distance = null } = {}) {
  await admin.query("INSERT INTO ride_participants (ride_id, account_id, first_joined_at, joined_at, left_at, distance_m) VALUES ($1, $2, $3, $3, $4, $5)",
    [rideId, accountId, at, leftAt, distance]);
}

test("my rides list live then planned rides from every current community, and history and totals follow membership", async () => {
  const other = await fixtureCommunity(second), outside = await fixtureCommunity(first), archived = await fixtureCommunity(second);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $3, 'Member'), ($2, $3, 'Co-leader')",
    [other, archived, accounts[2]]);
  await admin.query("UPDATE communities SET name = 'Other fixture' WHERE id = $1", [other]);
  const earlierLive = await insertRide(community, { state: "active", startedAt: "2026-01-01T10:00:00Z" });
  const laterLive = await insertRide(community, { state: "active", startedAt: "2026-01-01T11:00:00Z" });
  await joinedBy(earlierLive, accounts[2], "2026-01-01T10:05:00Z");
  const planned = await insertRide(community, { scheduledFor: "2030-02-01T07:00:00Z" });
  const now = await insertRide(community, { createdAt: "2026-01-01T00:00:00Z" });
  const otherPlanned = await insertRide(other, { scheduledFor: "2030-01-15T07:00:00Z" });
  await insertRide(outside, { scheduledFor: "2030-01-10T07:00:00Z" });
  await insertRide(archived, { scheduledFor: "2030-01-10T07:00:00Z" });
  await admin.query("UPDATE communities SET archived_at = now() WHERE id = $1", [archived]);
  const done = await insertRide(community, { state: "completed", startedAt: "2026-01-02T08:00:00Z", endedAt: "2026-01-02T10:00:00Z" });
  const otherDone = await insertRide(other, { state: "completed", startedAt: "2026-01-03T08:00:00Z", endedAt: "2026-01-03T09:00:00Z" });
  const outsideDone = await insertRide(outside, { state: "completed", startedAt: "2026-01-04T08:00:00Z", endedAt: "2026-01-04T09:00:00Z" });
  await joinedBy(done, accounts[2], "2026-01-02T08:00:00Z", { leftAt: "2026-01-02T10:00:00Z" });
  await joinedBy(otherDone, accounts[2], "2026-01-03T08:00:00Z", { leftAt: "2026-01-03T09:00:00Z", distance: 5000 });
  await joinedBy(outsideDone, accounts[2], "2026-01-04T08:00:00Z", { leftAt: "2026-01-04T09:00:00Z", distance: 9000 });

  const upcoming = await checked(await request("/v1/me/rides", "GET", undefined, member), 200, "/v1/me/rides");
  assert.deepEqual(upcoming.rides.map((entry) => entry.ride.id), [laterLive, earlierLive, now, otherPlanned, planned]);
  assert.equal(upcoming.nextCursor, null);
  assert.deepEqual(upcoming.rides[0].community, { id: community, name: "Workflow fixture", role: "Member" });
  assert.deepEqual(upcoming.rides[3].community, { id: other, name: "Other fixture", role: "Member" });
  assert.equal(upcoming.rides[1].ride.joined, true); assert.equal(upcoming.rides[0].ride.joined, false);
  // Each ride reads as the community's own list shows it.
  const listed = (await checked(await request(base(), "GET", undefined, member), 200, scope)).rides;
  assert.deepEqual(upcoming.rides[1].ride, listed.find((ride) => ride.id === earlierLive));

  const history = await checked(await request("/v1/me/rides/history", "GET", undefined, member), 200, "/v1/me/rides/history");
  assert.deepEqual(history.rides.map((entry) => [entry.ride.id, entry.community.id, entry.durationSeconds, entry.distanceMeters]),
    [[otherDone, other, 3600, 5000], [done, community, 7200, null]]);
  const statsPath = "/v1/me/rides/history/stats";
  assert.deepEqual(await checked(await request(statsPath, "GET", undefined, member), 200, statsPath),
    { completedRides: 2, totalDurationSeconds: 10800, latestRideAt: "2026-01-03T09:00:00.000Z", measuredRides: 1, totalDistanceMeters: 5000 });
  // A ride outside the rider's communities is no cursor.
  assert.deepEqual((await checked(await request(`/v1/me/rides/history?after=${outsideDone}`, "GET", undefined, member), 200,
    "/v1/me/rides/history")).rides, []);

  // Leaving a community takes its rides, its history and its totals away.
  await admin.query("DELETE FROM community_memberships WHERE community_id = $1 AND account_id = $2", [other, accounts[2]]);
  assert.deepEqual((await checked(await request("/v1/me/rides", "GET", undefined, member), 200, "/v1/me/rides")).rides.map((entry) => entry.ride.id),
    [laterLive, earlierLive, now, planned]);
  assert.deepEqual((await checked(await request("/v1/me/rides/history", "GET", undefined, member), 200, "/v1/me/rides/history"))
    .rides.map((entry) => entry.ride.id), [done]);
  assert.equal((await checked(await request(statsPath, "GET", undefined, member), 200, statsPath)).completedRides, 1);

  await admin.query("UPDATE accounts SET state = 'deactivated' WHERE id = $1", [accounts[2]]);
  for (const path of ["/v1/me/rides", "/v1/me/rides/history", statsPath]) await checked(await request(path, "GET", undefined, member), 403, path);
});

test("my upcoming rides page across communities without repeating or skipping tied rides", async () => {
  const other = await fixtureCommunity(second);
  await admin.query("INSERT INTO community_memberships (community_id, account_id, role) VALUES ($1, $2, 'Member')", [other, accounts[2]]);
  for (const communityId of [community, other]) {
    await admin.query(`INSERT INTO rides (community_id, created_by, mode, scheduled_for, created_at)
      SELECT $1, $2, 'scheduled', '2030-01-01T07:00:00Z'::timestamptz, '2026-01-01T00:00:00Z'::timestamptz FROM generate_series(1, 30)`,
    [communityId, accounts[0]]);
  }
  const live = await insertRide(other, { state: "active", startedAt: "2026-01-01T10:00:00Z" });
  const firstPage = await checked(await request("/v1/me/rides", "GET", undefined, member), 200, "/v1/me/rides");
  assert.equal(firstPage.rides.length, 50); assert.ok(firstPage.nextCursor);
  assert.equal(firstPage.rides[0].ride.id, live);
  const secondPage = await checked(await request(`/v1/me/rides?after=${firstPage.nextCursor}`, "GET", undefined, member), 200, "/v1/me/rides");
  assert.equal(secondPage.rides.length, 11); assert.equal(secondPage.nextCursor, null);
  assert.equal(new Set([...firstPage.rides, ...secondPage.rides].map((entry) => entry.ride.id)).size, 61);
  const outside = await fixtureCommunity(first);
  const stranger = await insertRide(outside);
  assert.deepEqual((await checked(await request(`/v1/me/rides?after=${stranger}`, "GET", undefined, member), 200, "/v1/me/rides")).rides, []);
  await checked(await request("/v1/me/rides?after=invalid", "GET", undefined, member), 400, "/v1/me/rides");
});
