import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { ForbiddenException } from "@nestjs/common";

import { encode, leg } from "./polyline.mjs";

const require = createRequire(import.meta.url);
const { RideRouteService, polylinePoints } = require("../dist/rides/ride-route.service.js");
const id = "11111111-1111-4111-8111-111111111111";
const communityId = "22222222-2222-4222-8222-222222222222";
const destination = { latitude: 23.8, longitude: 90.4 };
const breakpoints = [{ latitude: -90, longitude: -180 }, { latitude: 90, longitude: 180 }];
const empty = { destination: null, breakpoints: [] };
function row(plan = empty, revision = 0, state = "draft", road = null) {
  return { id, community_id: communityId, state, route_plan: plan, route_road: road, route_revision: revision };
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
  assert.deepEqual(await service.get("fixture", communityId, id), { id, communityId, revision: 0, ...empty, road: null });
  const value = await service.replace("fixture", communityId, id, { expectedRevision: 0, ...plan });
  assert.deepEqual(value, { id, communityId, revision: 1, ...plan, road: null });
  assert.deepEqual(calls, [["fixture", communityId, "membership"], ["fixture", communityId, "manage_rides"]]);
  assert.deepEqual(queries[0][1], [id, communityId]);
  assert.deepEqual(queries[2][1], [id, JSON.stringify(plan), null]);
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

test("stop names are normalized, stored only when present and returned unchanged", async () => {
  const named = { destination: { ...destination, name: "  Cafe\u0301 Hills\u00a0" },
    breakpoints: [{ ...breakpoints[0], name: null }, { ...breakpoints[1], name: "\u{1f3cd}".repeat(80) }] };
  const stored = { destination: { ...destination, name: "Caf\u00e9 Hills" }, breakpoints: [breakpoints[0], { ...breakpoints[1], name: "\u{1f3cd}".repeat(80) }] };
  const { service, queries } = fixture([[row()], [row(stored, 1)], [row(stored, 1)]]);
  const value = await service.replace("fixture", communityId, id, { expectedRevision: 0, ...named });
  assert.deepEqual(JSON.parse(queries[1][1][1]), stored);
  assert.deepEqual(value, { id, communityId, revision: 1, ...stored, road: null });
  assert.equal(Object.hasOwn(value.breakpoints[0], "name"), false);
  for (const object of [value.destination, ...value.breakpoints]) assert.ok(Object.isFrozen(object));
  assert.deepEqual(await service.get("fixture", communityId, id), value);
});

test("stop names must be text of 1 to 80 characters without control characters", async () => {
  const { service, queries } = fixture([]);
  for (const name of ["", "   ", "\u00a0", "x".repeat(81), "\u{1f3cd}".repeat(81), "Hill\nRoad", "Hill\u0085Road", "\ud800", 5, true, {}, []]) {
    for (const plan of [{ destination: { ...destination, name }, breakpoints: [] }, { destination: null, breakpoints: [{ ...destination, name }] }]) {
      await assert.rejects(service.replace("fixture", communityId, id, { expectedRevision: 0, ...plan }), (error) => error.getStatus() === 400);
    }
  }
  assert.equal(queries.length, 0);
});

test("polylines are counted only when well formed and inside WGS84", () => {
  // Google's example, read with six decimal places.
  assert.equal(polylinePoints("_p~iF~ps|U_ulLnnqC_mqNvxq`@"), 3);
  assert.equal(polylinePoints(encode([[23.8103, 90.4125], [-90, -180], [90, 180]])), 3);
  assert.equal(polylinePoints(""), 0);
  for (const text of ["_p~iF~ps|U_ulLnnqC_mqNvxq`", "_p~iF ~ps|U", encode([[90.000001, 0]]), encode([[0, -180.000001]]), "~~~~~~~~?", "\u00ff?"]) {
    assert.equal(polylinePoints(text), null, text);
  }
});

test("a road route is saved with one checked leg per pair of stops, and reads return it as saved", async () => {
  const plan = { destination, breakpoints };
  const road = { mode: "bicycle", legs: [leg(breakpoints[0], breakpoints[1], 0), leg(breakpoints[1], destination, 20000000)] };
  const { service, queries } = fixture([[row()], [row(plan, 1, "draft", road)], [row(plan, 1, "draft", road)]]);
  const value = await service.replace("fixture", communityId, id, { expectedRevision: 0, ...plan, road });
  assert.deepEqual(JSON.parse(queries[1][1][2]), road);
  assert.deepEqual(value, { id, communityId, revision: 1, ...plan, road });
  for (const object of [value.road, value.road.legs, ...value.road.legs]) assert.ok(Object.isFrozen(object));
  assert.notEqual(value.road.legs, road.legs);
  assert.deepEqual(await service.get("fixture", communityId, id), value);
  // Leaving `road` out, or sending null, saves the stops without a road route.
  for (const input of [{ expectedRevision: 1, ...plan }, { expectedRevision: 1, ...plan, road: null }]) {
    const { service: other, queries: written } = fixture([[row(plan, 1, "draft", road)], [row(plan, 2)]]);
    assert.equal((await other.replace("fixture", communityId, id, input)).road, null);
    assert.equal(written[1][1][2], null);
  }
});

test("a road route must match the stops, stay small and hold real points", async () => {
  const plan = { destination, breakpoints };
  const legs = [leg(breakpoints[0], breakpoints[1]), leg(breakpoints[1], destination)];
  const long = encode(Array.from({ length: 2501 }, (_, i) => [23 + i / 1e4, 90]));
  const { service, queries } = fixture([]);
  for (const road of [[], "road", { mode: "drive", legs }, { mode: "motorcycle", legs, extra: true }, { mode: "motorcycle" },
    { mode: "motorcycle", legs: legs.slice(1) }, { mode: "motorcycle", legs: [...legs, legs[0]] }, { mode: "motorcycle", legs: Array(2) },
    { mode: "motorcycle", legs: [legs[0], null] }, { mode: "motorcycle", legs: [legs[0], { ...legs[1], extra: 1 }] },
    { mode: "motorcycle", legs: [legs[0], { points: legs[1].points }] },
    ...[-1, 1.5, 20000001, "12", NaN].map((distanceMeters) => ({ mode: "motorcycle", legs: [legs[0], { ...legs[1], distanceMeters }] })),
    ...["", encode([[23.8, 90.4]]), "_p~iF ~ps|U", encode([[91, 0], [0, 0]]), 5].map((points) => ({ mode: "motorcycle", legs: [legs[0], { distanceMeters: 1, points }] })),
    { mode: "motorcycle", legs: [{ distanceMeters: 1, points: long }, { distanceMeters: 1, points: long }] }]) {
    await assert.rejects(service.replace("fixture", communityId, id, { expectedRevision: 0, ...plan, road }), (error) => error.getStatus() === 400);
  }
  // A road route needs two stops or more.
  for (const stops of [empty, { destination, breakpoints: [] }]) {
    await assert.rejects(service.replace("fixture", communityId, id, { expectedRevision: 0, ...stops, road: { mode: "motorcycle", legs: [] } }),
      (error) => error.getStatus() === 400);
  }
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
