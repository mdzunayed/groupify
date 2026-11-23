import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { ForbiddenException } from "@nestjs/common";

const require = createRequire(import.meta.url);
const { RideRouteService } = require("../dist/rides/ride-route.service.js");
const id = "11111111-1111-4111-8111-111111111111";
const communityId = "22222222-2222-4222-8222-222222222222";
const destination = { latitude: 23.8, longitude: 90.4 };
const breakpoints = [{ latitude: -90, longitude: -180 }, { latitude: 90, longitude: 180 }];
const empty = { destination: null, breakpoints: [] };
function row(plan = empty, revision = 0, state = "draft") {
  return { id, community_id: communityId, state, route_plan: plan, route_revision: revision };
}
function fixture(rows) {
  const calls = [];
  const queries = [];
  const access = { withManagementCapability: async (...args) => {
    calls.push(args.slice(0, 3));
    return args[3]({ query: async (...query) => { queries.push(query); return { rows: rows.shift() }; } }, { communityId });
  } };
  access.withMembership = (token, scope, operation) => access.withManagementCapability(token, scope, "membership", operation);
  const service = new RideRouteService(access);
  return { service, calls, queries };
}

test("route reads and replacements use community ride authority and return deeply frozen canonical data", async () => {
  const plan = { destination, breakpoints };
  const { service, calls, queries } = fixture([[row()], [row()], [row(plan, 1)]]);
  assert.deepEqual(await service.get("fixture", communityId, id), { id, communityId, revision: 0, ...empty });
  const value = await service.replace("fixture", communityId, id, { expectedRevision: 0, ...plan });
  assert.deepEqual(value, { id, communityId, revision: 1, ...plan });
  assert.deepEqual(calls, [["fixture", communityId, "membership"], ["fixture", communityId, "manage_rides"]]);
  assert.deepEqual(queries[0][1], [id, communityId]);
  assert.deepEqual(queries[2][1], [id, JSON.stringify(plan)]);
  for (const object of [value, value.destination, value.breakpoints, ...value.breakpoints]) assert.ok(Object.isFrozen(object));
  assert.notEqual(value.destination, destination);
  assert.notEqual(value.breakpoints, breakpoints);
});

test("replacement validates strict complete intent, finite WGS84 points and dense breakpoint arrays before protected SQL", async () => {
  const valid = { expectedRevision: 0, destination, breakpoints: [] };
  const { service, queries } = fixture([]);
  const invalid = [null, [], {}, { ...valid, expectedRevision: -1 }, { ...valid, expectedRevision: 0.5 },
    { ...valid, expectedRevision: "0" }, { ...valid, expectedRevision: 2147483648 }, { ...valid, role: "Leader" },
    { ...valid, destination: undefined }, { ...valid, breakpoints: null }, { ...valid, breakpoints: Array(1) }];
  for (const badPoint of [null, {}, [], { latitude: "23.8", longitude: 90 }, { latitude: 91, longitude: 0 },
    { latitude: 0, longitude: -181 }, { latitude: NaN, longitude: 0 }, { latitude: 0, longitude: Infinity },
    { ...destination, actorId: id }]) {
    invalid.push({ ...valid, breakpoints: [badPoint] });
    if (badPoint !== null) invalid.push({ ...valid, destination: badPoint });
  }
  for (const input of invalid) await assert.rejects(service.replace("fixture", communityId, id, input), (error) => error.getStatus() === 400);
  assert.equal(queries.length, 0);
});

test("stale revisions, exhausted revisions and started/completed rides cannot be overwritten", async () => {
  for (const existing of [row(empty, 1), row(empty, 2147483647), row(empty, 0, "active"), row(empty, 0, "completed")]) {
    const { service, queries } = fixture([[existing]]);
    const expectedRevision = existing.route_revision === 2147483647 ? 2147483647 : 0;
    await assert.rejects(service.replace("fixture", communityId, id, { expectedRevision, ...empty }), (error) => error.getStatus() === 409);
    assert.equal(queries.length, 1);
  }
});

test("malformed IDs, missing scoped rides and denied membership return safe errors", async () => {
  const { service, queries } = fixture([[]]);
  for (const value of [null, "", `${id}\n`, `${id}' OR TRUE --`]) {
    await assert.rejects(service.get("fixture", communityId, value), (error) => error.getStatus() === 400);
  }
  assert.equal(queries.length, 0);
  await assert.rejects(service.get("fixture", communityId, id), (error) => error.getStatus() === 404);
  const denied = new RideRouteService({ withManagementCapability: async () => { throw new ForbiddenException(); } });
  await assert.rejects(denied.replace("fixture", communityId, id, { expectedRevision: 0, ...empty }), (error) => error.getStatus() === 403);
});

test("replacement copies intent before authorization can yield to a caller mutation", async () => {
  const input = { expectedRevision: 0, destination: { ...destination }, breakpoints: [{ ...destination }] };
  let saved;
  const service = new RideRouteService({ withManagementCapability: async (...args) => {
    input.destination.latitude = 0;
    input.breakpoints.length = 0;
    return args[3]({ query: async (_query, parameters) => {
      if (parameters.length === 2 && parameters[1] === communityId) return { rows: [row()] };
      saved = JSON.parse(parameters[1]);
      return { rows: [row(saved, 1)] };
    } }, { communityId });
  } });
  const value = await service.replace("fixture", communityId, id, input);
  assert.deepEqual(saved, { destination, breakpoints: [destination] });
  assert.deepEqual(value.breakpoints, [destination]);
});
