import assert from "node:assert/strict";
import { test } from "node:test";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { riderDistanceMetres, metresBetween, maxAccuracyM } = require("../dist/rides/ride-distance.js");

const start = Date.parse("2026-12-16T06:00:00.000Z");
// About 500 m north per step, a minute apart (30 km/h).
const point = (step, { accuracyM = 10, latitude = 23.8 + step * 0.0045, longitude = 90.4, seconds = step * 60 } = {}) =>
  ({ latitude, longitude, accuracyM, capturedAt: new Date(start + seconds * 1000) });

test("distance adds the moves between shared points, in whole metres", () => {
  const points = [point(0), point(1), point(2), point(3)];
  const expected = metresBetween(points[0], points[1]) + metresBetween(points[1], points[2]) + metresBetween(points[2], points[3]);
  assert.equal(riderDistanceMetres(points), Math.round(expected));
  assert.ok(Math.abs(riderDistanceMetres(points) - 1501) < 5);
});

test("a rider with no usable point has no distance, and one point is 0 m", () => {
  assert.equal(riderDistanceMetres([]), null);
  assert.equal(riderDistanceMetres([point(0, { accuracyM: maxAccuracyM + 1 })]), null);
  assert.equal(riderDistanceMetres([point(0)]), 0);
});

test("standing still collects nothing from GPS jitter", () => {
  const still = Array.from({ length: 30 }, (_, i) => point(0, { latitude: 23.8 + (i % 2) * 0.0001, seconds: i * 10 }));
  assert.equal(riderDistanceMetres(still), 0);
});

test("uncertain points and impossible jumps are skipped", () => {
  const clean = [point(0), point(1), point(2)];
  const noisy = [point(0), point(1, { latitude: 24.5, accuracyM: 500 }), point(1), point(1.5, { latitude: 25.3 }), point(2)];
  assert.equal(riderDistanceMetres(noisy), riderDistanceMetres(clean));
  // A point with the same time as the last counted one cannot be a move.
  assert.equal(riderDistanceMetres([point(0), point(1, { seconds: 0 })]), 0);
});

test("great-circle distance matches a known Dhaka leg", () => {
  // Shahbag to Gulshan 1 circle is about 5.1 km in a straight line.
  const metres = metresBetween({ latitude: 23.7389, longitude: 90.3956 }, { latitude: 23.7806, longitude: 90.4163 });
  assert.ok(metres > 5000 && metres < 5200, String(metres));
});
