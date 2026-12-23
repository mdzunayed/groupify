import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/polyline.dart';
import 'package:groupify/api/road_router.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/route_edit_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/motion.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/live_map.dart';
import 'package:groupify/widgets/map_imagery.dart';
import 'package:groupify/widgets/road_planner.dart';
import 'package:groupify/widgets/route_editor.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const key = '0123456789abcdef0123456789abcdef';
const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const base = '/v1/communities/$c/rides/$r';
const dhaka = RidePoint(23.8103, 90.4125);
const cafe = RidePoint(23.9, 90.5, name: 'Riverside Cafe');
const lake = RidePoint(24.0, 90.6, name: 'Lakeview Point');

http.Response json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Geoapify's routing answer: one feature with a MultiLineString of [longitude, latitude] positions.
http.Response geoapify(List<List<double>> positions, num distance, [int status = 200]) => json({
  'type': 'FeatureCollection',
  'features': [{'type': 'Feature', 'properties': {'mode': 'motorcycle', 'distance': distance, 'distance_units': 'meters', 'time': 900},
    'geometry': {'type': 'MultiLineString', 'coordinates': [positions]}}],
  'properties': {'mode': 'motorcycle'},
}, status);

/// The stand-in road between two stops: it bends through a point beside the straight line and is 30% longer.
int roadMetres(RidePoint from, RidePoint to) => (directKm(from.latitude, from.longitude, to.latitude, to.longitude) * 1300).round();

http.Response fakeRoad(http.Request request) {
  final [from, to] = [
    for (final waypoint in request.url.queryParameters['waypoints']!.split('|'))
      RidePoint(double.parse(waypoint.split(',')[0]), double.parse(waypoint.split(',')[1])),
  ];
  final bend = [(from.longitude + to.longitude) / 2 - 0.01, (from.latitude + to.latitude) / 2 + 0.01];
  return geoapify([[from.longitude, from.latitude], bend, [to.longitude, to.latitude]], roadMetres(from, to));
}

RoadRouter router(List<String> asked, {bool Function()? down}) => RoadRouter(key, client: MockClient((request) async {
  asked.add(request.url.queryParameters['waypoints']!);
  return down?.call() ?? false ? json({'statusCode': 500, 'error': 'Internal Server Error', 'message': 'down'}, 500) : fakeRoad(request);
}));

List<List<double>> positions(List<RidePoint> points) => [for (final p in points) [p.latitude, p.longitude]];

/// Lets the planner's pause pass and its requests finish.
Future<void> findRoad(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

void main() {
  tearDown(() {
    debugMapImagery = null;
    debugRoadRouter = null;
  });

  group('polylines', () {
    test('are encoded as the server reads them, and decoded back', () {
      // backend/checks/polyline.mjs encodes these points to the same text.
      const points = [RidePoint(23.8103, 90.4125), RidePoint(23.746512, 90.376046), RidePoint(-33.8688, 151.2093)];
      expect(encodePolyline(points), 'wngll@g|imkDvq{BjefA~{p{lBk}}_sB');
      expect(encodePolyline(const [RidePoint(0, 0), RidePoint(0.000001, -0.000001)]), '??A@');
      expect(positions(decodePolyline('wngll@g|imkDvq{BjefA~{p{lBk}}_sB')), positions(points));
      expect(decodePolyline(''), isEmpty);
    });

    test('malformed text and points outside WGS84 are refused, as the server refuses them', () {
      for (final text in ['?', 'wngll@g|imkDvq{BjefA~{p{lBk}}_s', '?? ?', '??\u007f?', '~~~~~~~~?']) {
        expect(() => decodePolyline(text), throwsFormatException, reason: text);
      }
      expect(positions(decodePolyline(encodePolyline(const [RidePoint(-90, 180)]))), [[-90, 180]]);
      expect(() => decodePolyline(encodePolyline(const [RidePoint(90.000001, 0)])), throwsFormatException);
    });

    test('simplifying keeps the ends and the bends, and drops points along a straight road', () {
      final line = [
        for (var i = 0; i <= 10; i++) RidePoint(23.8, double.parse((90.4 + i * 0.001).toStringAsFixed(3))),
        const RidePoint(23.81, 90.41),
      ];
      expect(positions(simplifyLine(line, 5)), [[23.8, 90.4], [23.8, 90.41], [23.81, 90.41]]);
      expect(simplifyLine(line.sublist(0, 2), 5), line.sublist(0, 2));
    });

    test('a long winding road route is simplified to what the server keeps, and a short one keeps every bend', () {
      final lines = [
        for (var leg = 0; leg < 20; leg++) [
          for (var i = 0; i < 400; i++) RidePoint(23 + leg * 0.05 + i * 0.0001, 90 + (i.isEven ? 0 : 0.0005)),
        ],
      ];
      final fitted = fitRoadLines(lines);
      expect(fitted.fold(0, (total, line) => total + line.length), lessThanOrEqualTo(roadPointLimit));
      expect(fitted.fold(0, (total, line) => total + encodePolyline(line).length), lessThanOrEqualTo(roadCharacterLimit));
      for (var i = 0; i < lines.length; i++) {
        expect(fitted[i].first, lines[i].first);
        expect(fitted[i].last, lines[i].last);
      }
      const short = [RidePoint(23.8, 90.4), RidePoint(23.801, 90.402), RidePoint(23.8, 90.404)];
      expect(fitRoadLines([short]).single, short);
    });
  });

  group('saved road routes', () {
    Map<String, Object?> route(Object? road, {int breakpoints = 1}) => {'id': r, 'communityId': c, 'revision': 2,
      'destination': {'latitude': 24.0, 'longitude': 90.6, 'name': null},
      'breakpoints': [for (var i = 0; i < breakpoints; i++) {'latitude': 23.9, 'longitude': 90.5, 'name': null}], 'road': road};
    final points = encodePolyline(const [RidePoint(23.9, 90.5), RidePoint(23.95, 90.52), RidePoint(24.0, 90.6)]);

    test('are read when they fit the stops, and left out when they do not', () {
      final road = RoutePlan.fromJson(route({'mode': 'bicycle', 'legs': [{'distanceMeters': 14250, 'points': points}]})).road!;
      expect(road.mode, RoadMode.bicycle);
      expect(road.km, 14.25);
      expect(road.legs.single.points, hasLength(3));
      expect(road.toJson(), {'mode': 'bicycle', 'legs': [{'distanceMeters': 14250, 'points': points}]});
      expect(road.sameAs(RoadRoute.tryParse(road.toJson(), stops: 2)), isTrue);
      expect(road.sameAs(RoadRoute(mode: RoadMode.motorcycle, legs: road.legs)), isFalse);
      expect(road.sameAs(null), isFalse);

      expect(RoutePlan.fromJson(route(null)).road, isNull);
      expect(RoutePlan.fromJson(route(null)..remove('road')).road, isNull);
      for (final bad in <Object>[
        {'mode': 'drive', 'legs': [{'distanceMeters': 1, 'points': points}]},
        {'mode': 'bicycle', 'legs': [{'distanceMeters': 1, 'points': points}, {'distanceMeters': 1, 'points': points}]},
        {'mode': 'bicycle', 'legs': [{'distanceMeters': 1, 'points': 'not a polyline'}]},
        {'mode': 'bicycle', 'legs': [{'distanceMeters': 1, 'points': encodePolyline(const [RidePoint(23.9, 90.5)])}]},
        {'mode': 'bicycle', 'legs': []},
        'road',
      ]) {
        expect(RoutePlan.fromJson(route(bad)).road, isNull, reason: '$bad');
      }
      expect(RoutePlan.fromJson(route({'mode': 'bicycle', 'legs': [{'distanceMeters': 1, 'points': points}]}, breakpoints: 2)).road, isNull);
    });

    test('are sent with the stops, and a save without one sends no road', () async {
      final bodies = <Map<String, dynamic>>[];
      final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        bodies.add(body);
        return json({'id': r, 'communityId': c, 'revision': (body['expectedRevision'] as int) + 1,
          'destination': {'name': null, ...body['destination'] as Map<String, dynamic>},
          'breakpoints': [for (final point in body['breakpoints'] as List) {'name': null, ...point as Map<String, dynamic>}],
          'road': body['road']});
      }));
      final road = RoadRoute(mode: RoadMode.motorcycle, legs: [const RoadLeg(distanceMeters: 15400, points: [dhaka, RidePoint(23.85, 90.47), cafe])]);
      final saved = await api.saveRoute(c, r, expectedRevision: 0, destination: cafe, breakpoints: const [dhaka], road: road);
      expect(bodies.last['road'], {'mode': 'motorcycle', 'legs': [
        {'distanceMeters': 15400, 'points': encodePolyline(const [dhaka, RidePoint(23.85, 90.47), cafe])},
      ]});
      expect(saved.road!.km, 15.4);
      expect(saved.road!.sameAs(road), isTrue);
      final cleared = await api.saveRoute(c, r, expectedRevision: 1, destination: cafe, breakpoints: const [dhaka]);
      expect(bodies.last.containsKey('road'), isFalse);
      expect(cleared.road, isNull);
    });
  });

  group('Geoapify routing', () {
    test('asks for the road between two stops, latitude first, for the ride type', () {
      final uri = RoadRouter(key).uri(dhaka, cafe, RoadMode.bicycle);
      expect(uri.origin, 'https://api.geoapify.com');
      expect(uri.path, '/v1/routing');
      expect(uri.queryParameters, {'waypoints': '23.8103,90.4125|23.9,90.5', 'mode': 'bicycle', 'apiKey': key});
    });

    test('reads the road from the GeoJSON answer, and a failure or a malformed answer says so', () async {
      Future<RoadLeg> leg(Future<http.Response> Function() answer, [RidePoint to = cafe]) =>
          RoadRouter(key, client: MockClient((_) => answer())).leg(dhaka, to, RoadMode.motorcycle);
      final found = await leg(() async => geoapify([[90.4125, 23.8103], [90.4125, 23.8103], [90.45, 23.85], [90.5, 23.9]], 15432.6));
      expect(found.distanceMeters, 15433);
      expect(positions(found.points), [[23.8103, 90.4125], [23.85, 90.45], [23.9, 90.5]]);
      expect(positions((await leg(() async => geoapify([[90.4125, 23.8103]], 3))).points), positions(const [dhaka, cafe]));

      for (final answer in [
        geoapify([[90.4, 23.8], [90.5, 23.9]], 100, 400),
        json({'statusCode': 400, 'error': 'Bad Request', 'message': 'Route not found'}, 400),
        json({'type': 'FeatureCollection', 'features': []}),
        http.Response('not json', 200),
        geoapify([[190.0, 23.8], [90.5, 23.9]], 100),
        geoapify([[90.4, 23.8], [90.5, 23.9]], -1),
      ]) {
        await expectLater(leg(() async => answer), throwsA(isA<RoadRouteException>()), reason: answer.body);
      }
      await expectLater(leg(() async => throw http.ClientException('offline')), throwsA(isA<RoadRouteException>()));
      // Two stops in the same place need no request.
      final same = await leg(() async => fail('No request was expected'), const RidePoint(23.8103, 90.4125));
      expect(same.distanceMeters, 0);
    });
  });

  group('finding the road while planning', () {
    testWidgets('waits for a pause in editing, asks for each leg once, and keeps the legs it found', (tester) async {
      final asked = <String>[];
      final draft = RouteDraft();
      final planner = RoadPlanner(draft: draft, mode: RoadMode.motorcycle, router: router(asked));
      addTearDown(() {
        planner.dispose();
        draft.dispose();
      });
      expect(planner.status, RoadStatus.none);
      draft.setDestination(lake);
      draft.addBreakpoint(dhaka);
      expect(planner.status, RoadStatus.finding);
      await tester.pump(const Duration(milliseconds: 599));
      // Another edit starts the pause again.
      draft.addBreakpoint(cafe);
      await tester.pump(const Duration(milliseconds: 599));
      expect(asked, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(asked, ['23.8103,90.4125|23.9,90.5', '23.9,90.5|24.0,90.6']);
      expect(planner.status, RoadStatus.ready);
      expect([for (final leg in planner.legs) leg!.distanceMeters], [roadMetres(dhaka, cafe), roadMetres(cafe, lake)]);
      final road = planner.road!;
      expect(road.mode, RoadMode.motorcycle);
      expect(road.legs.first.points, hasLength(3));
      expect(identical(planner.road, road), isTrue);

      // Renaming a stop asks for nothing; reordering asks only for the new legs, once.
      draft.nameBreakpoint(0, 'Start');
      draft.moveBreakpoint(1, 0);
      await findRoad(tester);
      expect(asked, hasLength(4));
      draft.moveBreakpoint(1, 0);
      expect(planner.status, RoadStatus.ready);
      await findRoad(tester);
      expect(asked, hasLength(4));
    });

    testWidgets('a leg whose road cannot be found leaves the route without a road until it is asked for again',
        (tester) async {
      final asked = <String>[];
      var down = true;
      final draft = RouteDraft(destination: cafe, breakpoints: const [dhaka]);
      final planner = RoadPlanner(draft: draft, mode: RoadMode.motorcycle, router: router(asked, down: () => down));
      addTearDown(() {
        planner.dispose();
        draft.dispose();
      });
      await findRoad(tester);
      expect(planner.status, RoadStatus.failed);
      expect(planner.legs, [null]);
      expect(planner.road, isNull);
      // A failed leg is not asked for again on its own.
      draft.nameDestination('Cafe');
      await findRoad(tester);
      expect(asked, hasLength(1));

      down = false;
      planner.retry();
      expect(planner.status, RoadStatus.finding);
      await tester.pump();
      expect(asked, hasLength(2));
      expect(planner.status, RoadStatus.ready);
    });

    testWidgets('a saved road route is used as it was; settling asks at once, for the ride type', (tester) async {
      final asked = <String>[];
      final draft = RouteDraft(destination: lake, breakpoints: const [dhaka, cafe]);
      final saved = RoadRoute(mode: RoadMode.motorcycle, legs: const [
        RoadLeg(distanceMeters: 15000, points: [dhaka, cafe]),
        RoadLeg(distanceMeters: 16000, points: [cafe, lake]),
      ]);
      final planner = RoadPlanner(draft: draft, mode: RoadMode.motorcycle, saved: saved, router: router(asked));
      addTearDown(() {
        planner.dispose();
        draft.dispose();
      });
      expect(planner.status, RoadStatus.ready);
      expect(identical(planner.road, saved), isTrue);

      planner.mode = RoadMode.bicycle;
      expect(planner.status, RoadStatus.finding);
      expect(planner.road, isNull);
      await planner.settle();
      expect(asked, hasLength(2));
      expect(planner.road!.mode, RoadMode.bicycle);
      planner.mode = RoadMode.motorcycle;
      expect(identical(planner.road, saved), isTrue);
      await findRoad(tester);
      expect(asked, hasLength(2));
    });

    testWidgets('a build without a map key asks for no road', (tester) async {
      final draft = RouteDraft(destination: cafe, breakpoints: const [dhaka]);
      final planner = RoadPlanner(draft: draft, mode: RoadMode.motorcycle);
      addTearDown(() {
        planner.dispose();
        draft.dispose();
      });
      expect(planner.canFind, isFalse);
      expect(planner.status, RoadStatus.none);
      await planner.settle();
      await findRoad(tester);
      expect(planner.road, isNull);
    });
  });

  group('screens', () {
    Future<void> show(WidgetTester tester, Widget child) async {
      await tester.binding.setSurfaceSize(const Size(430, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: child))));
    }

    testWidgets('the planning map follows the road once it is found, and distances say "by road"', (tester) async {
      debugMapImagery = MapImagery.fromKey(key);
      final asked = <String>[];
      final draft = RouteDraft(breakpoints: const [dhaka, cafe]);
      final planner = RoadPlanner(draft: draft, mode: RoadMode.motorcycle, router: router(asked));
      addTearDown(() {
        planner.dispose();
        draft.dispose();
      });
      await show(tester, RoutePlanner(draft: draft, road: planner));
      final straight = directKm(dhaka.latitude, dhaka.longitude, cafe.latitude, cafe.longitude);
      expect(find.text('Finding the road between stops…'), findsOneWidget);
      expect(find.text('${km(straight)} straight-line'), findsOneWidget);
      expect(find.text('Distances are straight lines between stops, not road distances.'), findsOneWidget);
      // The line draws itself (page 76): nothing on the first frame, then it grows from the first stop. Halfway through
      // the draw, before the road is asked for, it is the straight dotted line, cut short.
      expect(tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines, isEmpty);
      await tester.pump(Motion.routeDraw ~/ 2);
      var lines = tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines;
      expect(lines.single.points, hasLength(2));
      expect(lines.single.pattern, isNot(const StrokePattern.solid()));
      expect(lines.single.points.first.latitude, dhaka.latitude);
      expect(lines.single.points.last.latitude, isNot(cafe.latitude));

      await findRoad(tester);
      await tester.pumpAndSettle();
      expect(asked, hasLength(1));
      final road = roadMetres(dhaka, cafe) / 1000;
      expect(find.text('Lines between stops follow the road for a motorcycle.'), findsOneWidget);
      expect(find.text('${km(road)} by road'), findsOneWidget);
      expect(find.textContaining('${km(road)} by road from stop 1'), findsOneWidget);
      expect(find.textContaining('straight lines'), findsNothing);
      lines = tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines;
      expect(lines.single.points, hasLength(3));
      expect(lines.single.pattern, const StrokePattern.solid());

      // A new stop is joined by a straight line until its road is found.
      draft.setDestination(lake);
      await tester.pump();
      expect(find.text('Finding the road between stops…'), findsOneWidget);
      expect(find.text('Distances without "by road" are straight lines between stops.'), findsOneWidget);
      await findRoad(tester);
      await tester.pumpAndSettle();
      expect(tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines.map((line) => line.points.length), [3, 3]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a road that cannot be found says so, keeps straight lines and can be asked for again', (tester) async {
      debugMapImagery = MapImagery.fromKey(key);
      final asked = <String>[];
      var down = true;
      final draft = RouteDraft(destination: lake, breakpoints: const [dhaka]);
      final planner = RoadPlanner(draft: draft, mode: RoadMode.bicycle, router: router(asked, down: () => down));
      addTearDown(() {
        planner.dispose();
        draft.dispose();
      });
      await show(tester, RoutePlanner(draft: draft, road: planner));
      await findRoad(tester);
      await tester.pumpAndSettle();
      expect(find.text('The road between some stops could not be found, so they are joined by straight lines.'), findsOneWidget);
      expect(find.text('Distances are straight lines between stops, not road distances.'), findsOneWidget);
      down = false;
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(asked, hasLength(2));
      expect(find.text('Lines between stops follow the road for a bicycle.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    Widget editor(ApiClient api, RoutePlan plan, {required ValueChanged<RoutePlan?> onSaved}) => AuthScope(
      auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(), home: Builder(builder: (context) => Scaffold(
        body: Center(child: TextButton(child: const Text('Open'), onPressed: () async {
          onSaved(await Navigator.of(context).push(MaterialPageRoute<RoutePlan>(builder: (_) => RouteEditScreen(
            community: Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader), rideId: r, plan: plan,
            vehicle: RiderType.motorcycle))));
        }))))));

    ApiClient echo(List<Map<String, dynamic>> bodies) => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        bodies.add(body);
        return json({'id': r, 'communityId': c, 'revision': (body['expectedRevision'] as int) + 1,
          'destination': {'name': null, ...body['destination'] as Map<String, dynamic>},
          'breakpoints': [for (final point in body['breakpoints'] as List) {'name': null, ...point as Map<String, dynamic>}],
          'road': body['road']});
      }));

    testWidgets('a route saved without a road can be saved again with the road found for it', (tester) async {
      debugMapImagery = MapImagery.fromKey(key);
      final asked = <String>[];
      debugRoadRouter = router(asked);
      final bodies = <Map<String, dynamic>>[];
      RoutePlan? saved;
      await tester.binding.setSurfaceSize(const Size(430, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor(echo(bodies), RoutePlan(revision: 3, destination: lake, breakpoints: const [dhaka]),
        onSaved: (plan) => saved = plan));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      Finder save() => find.widgetWithText(FilledButton, 'Save Route');
      expect(tester.widget<FilledButton>(save()).onPressed, isNull);

      await findRoad(tester);
      await tester.pumpAndSettle();
      expect(asked, hasLength(1));
      expect(tester.widget<FilledButton>(save()).onPressed, isNotNull);
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(bodies.single['expectedRevision'], 3);
      expect((bodies.single['road'] as Map)['mode'], 'motorcycle');
      expect(saved!.road!.km, roadMetres(dhaka, lake) / 1000);
    });

    testWidgets('a route saved with its road opens with it, asks for nothing, and saves a changed road', (tester) async {
      debugMapImagery = MapImagery.fromKey(key);
      final asked = <String>[];
      debugRoadRouter = router(asked);
      final bodies = <Map<String, dynamic>>[];
      final road = RoadRoute(mode: RoadMode.motorcycle, legs: const [RoadLeg(distanceMeters: 31000, points: [dhaka, RidePoint(23.9, 90.45), lake])]);
      await tester.binding.setSurfaceSize(const Size(430, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(editor(echo(bodies), RoutePlan(revision: 3, destination: lake, breakpoints: const [dhaka], road: road),
        onSaved: (_) {}));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('31 km by road'), findsOneWidget);
      expect(find.text('Lines between stops follow the road for a motorcycle.'), findsOneWidget);
      Finder save() => find.widgetWithText(FilledButton, 'Save Route');
      expect(tester.widget<FilledButton>(save()).onPressed, isNull);
      await findRoad(tester);
      expect(asked, isEmpty);

      // Saving right after an edit waits for the new leg's road rather than the pause.
      await tester.tap(find.text('Breakpoint'));
      await tester.pump();
      await tester.tap(find.text('Enter breakpoint coordinates'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Latitude, longitude'), '23.9, 90.5');
      await tester.tap(find.text('Add breakpoint'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(save());
      await tester.pump();
      await tester.pumpAndSettle();
      expect(asked, ['23.8103,90.4125|23.9,90.5', '23.9,90.5|24.0,90.6']);
      final sent = RoadRoute.tryParse(bodies.single['road'], stops: 3)!;
      expect([for (final leg in sent.legs) leg.distanceMeters], [roadMetres(dhaka, cafe), roadMetres(cafe, lake)]);
    });

    testWidgets('Ride Details gives distances along the saved road and draws it', (tester) async {
      final points = encodePolyline(const [RidePoint(23.8103, 90.4125), RidePoint(23.86, 90.44), RidePoint(23.9, 90.5)]);
      final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
        return switch ((request.method, request.url.path)) {
          ('GET', base) => json({'role': 'Leader', 'ride': {'id': r, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null,
            'title': 'Lakeside Loop Ride', 'vehicleType': 'bicycle', 'state': 'draft', 'createdAt': '2026-12-15T08:00:00.000Z',
            'startedAt': null, 'endedAt': null, 'joined': false}}),
          ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 3,
            'destination': {'latitude': 23.9, 'longitude': 90.5, 'name': 'Lakeview Point'},
            'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125, 'name': 'Riverside Cafe'}],
            'road': {'mode': 'bicycle', 'legs': [{'distanceMeters': 18420, 'points': points}]}}),
          _ => json({'statusCode': 404}, 404),
        };
      }));
      await tester.binding.setSurfaceSize(const Size(430, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(),
        home: RideScreen(community: Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader), rideId: r))));
      await tester.pumpAndSettle();
      expect(find.text('18 km by road · To Lakeview Point'), findsOneWidget);
      expect(find.bySemanticsLabel('Lakeview Point, Destination · 18 km by road from stop 1'), findsOneWidget);
      expect(find.text('Destination · 18 km by road from stop 1'), findsOneWidget);
      expect(find.text('Distances follow the road for a bicycle.'), findsOneWidget);
      await tester.tap(find.text('Route').first);
      await tester.pumpAndSettle();
      expect(find.text('Stops in saved order, joined by the road for a bicycle.'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Route preview with 1 breakpoints and a destination, joined by the road')), findsOneWidget);
    });

    test('the live map fits the saved road as well as the stops', () {
      final road = RoadRoute(mode: RoadMode.motorcycle, legs: const [RoadLeg(distanceMeters: 20000, points: [dhaka, RidePoint(24.2, 90.3), cafe])]);
      final fitted = LiveMap.content(RoutePlan(revision: 1, destination: cafe, breakpoints: const [dhaka], road: road), null, const []);
      expect(fitted.map((point) => point.latitude), contains(24.2));
    });
  });
}
