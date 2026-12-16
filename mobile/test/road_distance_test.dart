import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/navigation.dart';

const a = RidePoint(23.80, 90.40);

/// The road bends east through here between [a] and [b].
const m = RidePoint(23.825, 90.41);
const b = RidePoint(23.85, 90.40, name: 'Riverside Cafe');
const n = RidePoint(23.925, 90.40);
const c = RidePoint(24.00, 90.40, name: 'Lakeview Point');

/// Breakpoints [a] and [b] and the destination [c]. The road bends east through [m] on its 6 km to [b], then runs
/// straight north through [n] for 17 km to [c]; the lines are shorter than the road distances saved for them.
RoutePlan route({List<RoadLeg>? legs, List<RidePoint> breakpoints = const [a, b], RidePoint? destination = c}) =>
    RoutePlan(revision: 1, destination: destination, breakpoints: breakpoints, road: RoadRoute(mode: RoadMode.motorcycle,
      legs: legs ?? const [RoadLeg(distanceMeters: 6000, points: [a, m, b]), RoadLeg(distanceMeters: 17000, points: [b, n, c])]));

/// The point [km] east of [p] (west when negative).
RidePoint east(RidePoint p, double km) =>
    RidePoint(p.latitude, p.longitude + km / (111.32 * math.cos(p.latitude * math.pi / 180)));

/// The point a [fraction] of the way from [p] to [q].
RidePoint between(RidePoint p, RidePoint q, double fraction) => RidePoint(
    p.latitude + (q.latitude - p.latitude) * fraction, p.longitude + (q.longitude - p.longitude) * fraction);

void main() {
  group('a rider on the road', () {
    test('is measured along it, with each leg scaled to the road distance saved for it', () {
      final at = alongRoad(m, route())!;
      expect(at.next, 1);
      expect(at.nextKm, closeTo(3.0, 0.01));
      expect(at.endKm, closeTo(20.0, 0.01));
    });

    test('is placed at the closest point on the road when within 250 m of it', () {
      final beside = alongRoad(east(m, 0.2), route())!;
      expect(beside.next, 1);
      expect(beside.nextKm, closeTo(3.0, 0.01));
      // Beside the straight leg, halfway between b and c.
      final west = alongRoad(east(n, -0.2), route())!;
      expect(west.next, 2);
      expect(west.nextKm, closeTo(8.5, 0.01));
      expect(west.endKm, closeTo(8.5, 0.01));
    });

    test('more than 250 m from the road has no place on it', () {
      expect(alongRoad(east(m, 0.3), route()), isNull);
      // Halfway along the straight line from a to b, which the road does not take.
      expect(alongRoad(between(a, b, 0.5), route()), isNull);
      expect(alongRoad(const RidePoint(25.0, 91.0), route()), isNull);
    });

    test('within 150 m of a stop is heading to the stop after it', () {
      // 300 m before b the next stop is still b; 100 m before it, it is c, with the rest of the leg added.
      final before = alongRoad(between(b, m, 0.3 / _km(m, b)), route())!;
      expect(before.next, 1);
      expect(before.nextKm, closeTo(0.3 * 6 / (_km(a, m) + _km(m, b)), 0.001));
      final arriving = alongRoad(between(b, m, 0.1 / _km(m, b)), route())!;
      expect(arriving.next, 2);
      expect(arriving.nextKm, closeTo(17.0 + 0.1 * 6 / (_km(a, m) + _km(m, b)), 0.001));
      final at = alongRoad(b, route())!;
      expect(at.next, 2);
      expect(at.nextKm, closeTo(17.0, 0.001));
      expect(at.endKm, closeTo(17.0, 0.001));
    });

    test('at the end of the route has nothing left to ride', () {
      final at = alongRoad(c, route())!;
      expect(at.next, 2);
      expect(at.nextKm, closeTo(0, 1e-9));
      expect(at.endKm, closeTo(0, 1e-9));
      // A route that ends at its last breakpoint counts to that breakpoint.
      final open = alongRoad(m, route(legs: const [RoadLeg(distanceMeters: 6000, points: [a, m, b])], destination: null))!;
      expect(open.next, 1);
      expect(open.endKm, closeTo(3.0, 0.01));
    });

    test('passes a leg between two stops at the same place', () {
      const again = RidePoint(23.85, 90.40, name: 'Fuel stop');
      final plan = route(breakpoints: const [a, b, again], legs: const [
        RoadLeg(distanceMeters: 6000, points: [a, m, b]),
        RoadLeg(distanceMeters: 0, points: [b, again]),
        RoadLeg(distanceMeters: 17000, points: [again, n, c]),
      ]);
      final atM = alongRoad(m, plan)!;
      expect(atM.next, 1);
      expect(atM.endKm, closeTo(20.0, 0.01));
      final arriving = alongRoad(between(b, m, 0.1 / _km(m, b)), plan)!;
      expect(arriving.next, 3);
      expect(arriving.nextKm, closeTo(17.1, 0.01));
    });

    test('a long stretch of road beside the rider counts as one pass of it', () {
      // 101 points 55 m apart; the rider is 240 m off the road, so many short segments come near.
      final points = [for (var i = 0; i <= 100; i++) between(b, c, i / 100)];
      final plan = route(breakpoints: const [b], legs: [RoadLeg(distanceMeters: 17000, points: points)]);
      final at = alongRoad(east(n, 0.24), plan)!;
      expect(at.next, 1);
      expect(at.nextKm, closeTo(8.5, 0.01));
    });
  });

  group('a road that passes the rider twice', () {
    // Out to the top and back the same way: the rider at p could be on the way out or on the way back.
    const top = RidePoint(23.90, 90.40, name: 'Hilltop');
    const home = RidePoint(23.80, 90.40, name: 'Back home');
    const p = RidePoint(23.85, 90.40);
    final plan = route(breakpoints: const [a, top], destination: home, legs: const [
      RoadLeg(distanceMeters: 11000, points: [a, p, top]),
      RoadLeg(distanceMeters: 11000, points: [top, p, home]),
    ]);

    test('needs the rider\'s direction to tell which pass they are on', () {
      expect(alongRoad(p, plan), isNull);
      final out = alongRoad(p, plan, heading: 5)!;
      expect(out.next, 1);
      expect(out.nextKm, closeTo(5.5, 0.01));
      expect(out.endKm, closeTo(16.5, 0.01));
      final back = alongRoad(p, plan, heading: 178)!;
      expect(back.next, 2);
      expect(back.nextKm, closeTo(5.5, 0.01));
      expect(back.endKm, closeTo(5.5, 0.01));
      // Riding across the road matches neither pass.
      expect(alongRoad(p, plan, heading: 90), isNull);
    });

    test('needs no direction within 100 m of where it turns, since both passes give about the same distances', () {
      // 55 m before the top, the passes are 110 m apart along the road.
      final at = alongRoad(between(p, top, 0.99), plan)!;
      expect(at.next, 2);
      expect(at.endKm, closeTo(11.0, 0.1));
      // 280 m before it they are 560 m apart.
      expect(alongRoad(between(p, top, 0.95), plan), isNull);
    });
  });

  test('a route without a road, or with a road that does not fit its stops, has no road position', () {
    expect(alongRoad(m, RoutePlan(revision: 1, destination: c, breakpoints: const [a, b])), isNull);
    expect(alongRoad(m, route(legs: const [RoadLeg(distanceMeters: 6000, points: [a, m, b])])), isNull);
    expect(alongRoad(b, route(breakpoints: const [b], legs: const [RoadLeg(distanceMeters: 0, points: [b, b])],
      destination: const RidePoint(23.85, 90.40))), isNull);
  });

  group('the direction a rider moved in', () {
    test('comes from their latest shared point at least 50 m away', () {
      const trail = [RidePoint(23.800, 90.40), RidePoint(23.801, 90.40)];
      expect(headingOf(const RidePoint(23.802, 90.40), trail), closeTo(0, 0.01));
      // The latest point is only 22 m back, so the one before it gives the direction.
      expect(headingOf(const RidePoint(23.8012, 90.4001), trail), closeTo(4.2, 0.5));
      expect(headingOf(const RidePoint(23.799, 90.40), trail), closeTo(180, 0.01));
    });

    test('is unknown before the rider has moved 50 m', () {
      expect(headingOf(const RidePoint(23.8003, 90.40), const [RidePoint(23.800, 90.40)]), isNull);
      expect(headingOf(const RidePoint(23.80, 90.40), const []), isNull);
    });

    test('is measured clockwise from north', () {
      expect(bearing(a, east(a, 1)), closeTo(90, 0.01));
      expect(bearing(a, east(a, -1)), closeTo(270, 0.01));
      expect(bearing(c, a), closeTo(180, 0.01));
    });
  });
}

double _km(RidePoint p, RidePoint q) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(q.latitude - p.latitude), dLon = rad(q.longitude - p.longitude);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(p.latitude)) * math.cos(rad(q.latitude)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(h));
}
