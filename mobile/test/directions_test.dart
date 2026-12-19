import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/road_router.dart';
import 'package:groupify/live/directions.dart';
import 'package:groupify/live/navigation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const a = RidePoint(23.80, 90.40);
const m = RidePoint(23.825, 90.41);
const b = RidePoint(23.85, 90.40, name: 'Riverside Cafe');
const n = RidePoint(23.925, 90.40);
const c = RidePoint(24.00, 90.40, name: 'Lakeview Point');

/// Breakpoints [a] and [b] and the destination [c]: 6 km of road to [b], then 17 km to [c].
RoutePlan route() => RoutePlan(revision: 1, destination: c, breakpoints: const [a, b], road: RoadRoute(mode: RoadMode.motorcycle,
  legs: const [RoadLeg(distanceMeters: 6000, points: [a, m, b]), RoadLeg(distanceMeters: 17000, points: [b, n, c])]));

DirectionStep step(double metres, double seconds, String text, [String? type]) =>
    DirectionStep(distanceMeters: metres, seconds: seconds, text: text, type: type);

/// Geoapify's legs are a little shorter than the saved road (3 km where 6 km were saved, 17 km as saved).
final legs = [
  LegDirections(distanceMeters: 3000, seconds: 600, steps: [
    step(1000, 200, 'Drive north on Airport Road', 'StartAt'),
    step(2000, 400, 'Turn left onto Mirpur Road', 'Left'),
    step(0, 0, 'You have arrived at your destination', 'DestinationReached'),
  ]),
  LegDirections(distanceMeters: 17000, seconds: 1200, steps: [
    step(10000, 600, 'Drive north'),
    step(7000, 600, 'Bear right onto N3', 'SlightRight'),
    step(0, 0, 'You have arrived at your destination', 'DestinationReached'),
  ]),
];

void main() {
  group('route directions', () {
    test('place each instruction along the saved road, scaled to each saved leg', () {
      final directions = RouteDirections.build(route(), legs)!;
      expect([for (final m in directions.maneuvers) m.atKm], [0, 2, 6, 6, 16, 23]);
      expect(directions.totalSeconds, 1800);
    });

    test('call the end of each leg by its stop, so a breakpoint is not the destination', () {
      final texts = [for (final m in RouteDirections.build(route(), legs)!.maneuvers) m.text];
      expect(texts, contains('Arrive at Riverside Cafe'));
      expect(texts.last, 'Arrive at Lakeview Point');
      expect(texts, isNot(contains('You have arrived at your destination')));
    });

    test('give the next instruction ahead of the rider and how far it is', () {
      final directions = RouteDirections.build(route(), legs)!;
      expect(directions.next(1)!.maneuver.text, 'Turn left onto Mirpur Road');
      expect(directions.next(1)!.inKm, closeTo(1, 1e-9));
      expect(directions.next(10)!.maneuver.text, 'Bear right onto N3');
      expect(directions.next(20)!.maneuver.text, 'Arrive at Lakeview Point');
      expect(directions.next(23.5), isNull);
    });

    test('give the travel time left from Geoapify\'s step times', () {
      final directions = RouteDirections.build(route(), legs)!;
      expect(directions.secondsLeft(0), 1800);
      // Halfway along the first step of the second leg: 600 s of the first leg and 300 s of the second are behind.
      expect(directions.secondsLeft(11), closeTo(900, 1e-9));
      expect(directions.secondsLeft(30), 0);
    });

    test('do not fit a route with a different number of legs, or none', () {
      expect(RouteDirections.build(route(), legs.take(1).toList()), isNull);
      expect(RouteDirections.build(RoutePlan(revision: 1, destination: c, breakpoints: const [a, b]), legs), isNull);
    });

    test('use the position alongRoad gives on the road', () {
      final plan = route();
      final at = alongRoad(m, plan)!;
      final directions = RouteDirections.build(plan, legs)!;
      // Halfway along the first leg, past the turn at 2 km: the next instruction is arriving at the breakpoint, 3 km on.
      final next = directions.next(plan.road!.km - at.endKm)!;
      expect(next.maneuver.text, 'Arrive at Riverside Cafe');
      expect(next.inKm, closeTo(3, 0.01));
    });
  });

  test('travel times round up to the minute', () {
    expect(travelTime(10), '1\u00A0min');
    expect(travelTime(1500), '25\u00A0min');
    expect(travelTime(3600), '1\u00A0h');
    expect(travelTime(3900), '1\u00A0h 5\u00A0min');
  });

  group('Geoapify directions', () {
    http.Response answer(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});
    final body = {
      'type': 'FeatureCollection',
      'features': [{'type': 'Feature', 'properties': {'distance': 3000, 'time': 600, 'legs': [{'distance': 3000, 'time': 600, 'steps': [
        {'from_index': 0, 'to_index': 3, 'distance': 1000, 'time': 200, 'instruction': {'text': 'Drive north on Airport Road', 'type': 'StartAt'}},
        {'from_index': 3, 'to_index': 9, 'distance': 2000, 'time': 400, 'instruction': {'text': 'Turn left onto Mirpur Road', 'type': 'Left'}},
        {'from_index': 9, 'to_index': 9, 'distance': 0, 'time': 0, 'instruction': {'text': 'You have arrived', 'type': 'DestinationReached'}},
      ]}]}, 'geometry': {'type': 'MultiLineString', 'coordinates': [[[90.4, 23.8], [90.41, 23.825]]]}}],
    };

    test('ask for the steps\' instructions between two stops and read them', () async {
      late Uri asked;
      final router = RoadRouter('key', client: MockClient((request) async { asked = request.url; return answer(body); }));
      final leg = await router.directions(a, b, RoadMode.motorcycle);
      expect(asked.queryParameters['details'], 'instruction_details');
      expect(asked.queryParameters['waypoints'], '23.8,90.4|23.85,90.4');
      expect(asked.queryParameters['mode'], 'motorcycle');
      expect(leg.seconds, 600);
      expect([for (final s in leg.steps) s.text], ['Drive north on Airport Road', 'Turn left onto Mirpur Road', 'You have arrived']);
      expect(leg.steps[1].type, 'Left');
    });

    test('fail plainly when Geoapify fails or answers without instructions', () async {
      final down = RoadRouter('key', client: MockClient((_) async => answer({'message': 'down'}, 500)));
      await expectLater(down.directions(a, b, RoadMode.motorcycle), throwsA(isA<RoadRouteException>()));
      final bare = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
      ((((bare['features'] as List)[0] as Map)['properties'] as Map)['legs'] as List)[0]['steps'][0].remove('instruction');
      final odd = RoadRouter('key', client: MockClient((_) async => answer(bare)));
      await expectLater(odd.directions(a, b, RoadMode.motorcycle), throwsA(isA<RoadRouteException>()));
    });

    test('need no request between two stops in the same place', () async {
      final router = RoadRouter('key', client: MockClient((_) async => fail('asked')));
      expect((await router.directions(a, a, RoadMode.bicycle)).steps, isEmpty);
    });
  });
}
