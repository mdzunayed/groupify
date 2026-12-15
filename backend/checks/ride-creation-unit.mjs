import assert from "node:assert/strict";
import { test } from "node:test";
import { createRequire } from "node:module";
import { ForbiddenException } from "@nestjs/common";
import { NestFactory } from "@nestjs/core";

import { assertSharedErrorResponse } from "./api-contract.mjs";

const require = createRequire(import.meta.url);
const { RideCreationService } = require("../dist/rides/ride-creation.service.js");
const { AppModule } = require("../dist/app.module.js");
const communityId = "11111111-1111-4111-8111-111111111111";
const accountId = "22222222-2222-4222-8222-222222222222";
const id = "33333333-3333-4333-8333-333333333333";

function fixture(rows = []) {
  const calls = [];
  const queries = [];
  const service = new RideCreationService({ withManagementCapability: async (...args) => {
    calls.push(args.slice(0, 3));
    return args[3]({ query: async (...query) => { queries.push(query); return { rows }; } }, { communityId, accountId, role: "Co-leader" });
  } });
  return { service, calls, queries };
}

test("ride drafts reject unknown selectors, lifecycle grants and malformed internal schedules before SQL", async () => {
  const { service, queries } = fixture();
  for (const input of [undefined, null, [], "immediate", {}, { mode: "active" },
    { mode: "immediate", scheduledFor: null }, { mode: "immediate", accountId }, { mode: "immediate", state: "active" },
    { mode: "immediate", leaderId: accountId }, { mode: "immediate", participants: [] }, { mode: "immediate", tracking: true },
    { mode: "scheduled" }, { mode: "scheduled", scheduledFor: "2099-01-01T00:00:00.000Z" },
    { mode: "scheduled", scheduledFor: new Date(NaN) }, { mode: "scheduled", scheduledFor: new Date("0000-01-01T00:00:00.000Z") },
    { mode: "scheduled", scheduledFor: new Date("+010000-01-01T00:00:00.000Z") },
    Object.assign(Object.create({ mode: "immediate" }), { accountId }),
    { mode: "immediate", title: null }, { mode: "immediate", title: 1 }, { mode: "immediate", title: "" }, { mode: "immediate", title: "  \t " },
    { mode: "immediate", title: "a".repeat(81) }, { mode: "immediate", title: "Line\nbreak" }, { mode: "immediate", title: "\ud800" },
    { mode: "immediate", vehicleType: null }, { mode: "immediate", vehicleType: "car" }, { mode: "immediate", vehicleType: "Motorcycle" },
    { mode: "scheduled", scheduledFor: new Date("2099-01-01T00:00:00.000Z"), title: [] },
  ]) await assert.rejects(service.create("fixture", communityId, input), (error) => error.getStatus() === 400);
  assert.equal(queries.length, 0);
});

test("ride creation reuses the scoped management seam and returns only immutable non-active metadata", async () => {
  for (const mode of ["immediate", "scheduled"]) {
    const date = mode === "scheduled" ? new Date("2099-01-01T00:00:00.000Z") : null;
    const { service, calls, queries } = fixture([{ id, community_id: communityId, mode, scheduled_for: date, title: null, vehicle_type: null, state: "draft" }]);
    const input = date ? { mode, scheduledFor: date } : { mode };
    const value = await service.create("fixture", communityId, input);
    assert.deepEqual(calls, [["fixture", communityId, "manage_rides"]]);
    assert.deepEqual(queries[0][1], [communityId, accountId, mode, date?.toISOString() ?? null, null, null]);
    assert.deepEqual(value, { id, communityId, mode, scheduledFor: date?.toISOString() ?? null, title: null, vehicleType: null, state: "draft" });
    assert.ok(Object.isFrozen(value));
  }
});

test("ride titles are NFC-normalized and trimmed, ride types are exact, and both are stored with the draft", async () => {
  const decomposed = "  Cafe\u0301 Hills Ride\u00a0 ";
  const longest = "\u{1F3CD}".repeat(80);
  for (const [title, vehicleType, stored] of [[decomposed, "motorcycle", "Caf\u00e9 Hills Ride"], [longest, "bicycle", longest], [undefined, "bicycle", null]]) {
    const { service, queries } = fixture([{ id, community_id: communityId, mode: "immediate", scheduled_for: null, title: stored, vehicle_type: vehicleType, state: "draft" }]);
    const value = await service.create("fixture", communityId, { mode: "immediate", ...(title === undefined ? {} : { title }), vehicleType });
    assert.deepEqual(queries[0][1].slice(4), [stored, vehicleType]);
    assert.equal(value.title, stored); assert.equal(value.vehicleType, vehicleType);
  }
});

test("keyed ride replays compare title and type, and older untitled receipts still replay", async () => {
  const key = "44444444-4444-4444-8444-444444444444";
  const row = { id, community_id: communityId, mode: "immediate", scheduled_for: null, title: "Sunday Hills Ride", vehicle_type: "motorcycle", state: "draft" };
  const replay = (intent, input) => {
    const queries = [];
    const service = new RideCreationService({ withManagementCapability: async (...args) => args[3]({ query: async (...query) => {
      queries.push(query); return { rows: query[0].includes("ride_creation_requests q") ? [{ ...row, ...intent.row, intent: intent.stored }] : [] };
    } }, { communityId, accountId, role: "Leader" }) });
    return { queries, result: service.create("fixture", communityId, input, key) };
  };
  const stored = { mode: "immediate", scheduledFor: null, title: "Sunday Hills Ride", vehicleType: "motorcycle" };
  const same = replay({ stored }, { mode: "immediate", title: " Sunday Hills Ride ", vehicleType: "motorcycle" });
  assert.deepEqual(await same.result, { id, communityId, mode: "immediate", scheduledFor: null, title: "Sunday Hills Ride", vehicleType: "motorcycle", state: "draft" });
  assert.equal(same.queries.length, 2);
  for (const input of [{ mode: "immediate", title: "Other ride", vehicleType: "motorcycle" }, { mode: "immediate", title: "Sunday Hills Ride", vehicleType: "bicycle" },
    { mode: "immediate", title: "Sunday Hills Ride" }, { mode: "immediate" }]) {
    await assert.rejects(replay({ stored }, input).result, (error) => error.getStatus() === 409);
  }
  const legacy = replay({ stored: { mode: "immediate", scheduledFor: null }, row: { title: null, vehicle_type: null } }, { mode: "immediate" });
  assert.deepEqual(await legacy.result, { id, communityId, mode: "immediate", scheduledFor: null, title: null, vehicleType: null, state: "draft" });
  await assert.rejects(replay({ stored: { mode: "immediate", scheduledFor: null }, row: { title: null, vehicle_type: null } },
    { mode: "immediate", title: "Late title" }).result, (error) => error.getStatus() === 409);
});

test("denied management never enters a write and database-rejected schedule is a safe bad request", async () => {
  const denied = new RideCreationService({ withManagementCapability: async () => { throw new ForbiddenException(); } });
  await assert.rejects(denied.create("fixture", communityId, { mode: "immediate" }), (error) => error.getStatus() === 403);
  const { service, queries } = fixture();
  await assert.rejects(service.create("fixture", communityId, { mode: "scheduled", scheduledFor: new Date(0) }), (error) => error.getStatus() === 400);
  assert.equal(queries.length, 1);
});

test("ride composition exposes no unscoped ride or participant HTTP route", async () => {
  const previous = process.env.GROUPIFY_DEV_WS_ENABLED;
  process.env.GROUPIFY_DEV_WS_ENABLED = "false";
  const app = await NestFactory.create(AppModule, { logger: false });
  try {
    await app.listen(0, "127.0.0.1");
    const url = await app.getUrl();
    for (const [method, route] of [["POST", "/v1/rides"], ["GET", `/v1/rides/${id}`],
      ["POST", `/v1/rides/${id}/join`], ["POST", `/v1/rides/${id}/start`], ["POST", `/v1/rides/${id}/end`]]) {
      const response = await fetch(`${url}${route}`, { method });
      assert.equal(response.status, 404); await assertSharedErrorResponse(response);
    }
  } finally {
    await app.close();
    if (previous === undefined) delete process.env.GROUPIFY_DEV_WS_ENABLED; else process.env.GROUPIFY_DEV_WS_ENABLED = previous;
  }
});
