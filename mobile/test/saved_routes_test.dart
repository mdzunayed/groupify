import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/polyline.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/saved_routes_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/road_planner.dart';
import 'package:groupify/widgets/route_editor.dart';
import 'package:groupify/widgets/saved_routes.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const loop = '44444444-4444-4444-8444-444444444444';
const cafeRun = '44444444-4444-4444-8444-444444444445';
const base = '/v1/communities/$c/rides/$r';

http.Response json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

const cafe = RidePoint(23.8103, 90.4125, name: 'Riverside Cafe');
const lake = RidePoint(23.9, 90.5, name: 'Lakeview Point');
final points = encodePolyline(const [RidePoint(23.8103, 90.4125), RidePoint(23.85, 90.45), RidePoint(23.9, 90.5)]);

Map<String, Object?> saved(String id, String name, {bool road = true, String createdAt = '2026-12-15T04:00:00.000Z'}) => {
  'id': id, 'name': name, 'destination': {'latitude': 23.9, 'longitude': 90.5, 'name': 'Lakeview Point'},
  'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125, 'name': 'Riverside Cafe'}],
  'road': road ? {'mode': 'motorcycle', 'legs': [{'distanceMeters': 18420, 'points': points}]} : null, 'createdAt': createdAt,
};

/// The rider's saved routes, kept like the server keeps them, and one planned ride with a route.
class RouteServer {
  RouteServer({List<Map<String, Object?>>? routes, this.full = false}) : routes = routes ?? [];
  final List<Map<String, Object?>> routes;
  final bool full;
  final requests = <String>[];
  final bodies = <Map<String, dynamic>>[];

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests.add('${request.method} ${request.url.path}');
    if (request.body.isNotEmpty) bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
    return switch ((request.method, request.url.path)) {
      ('GET', '/v1/me/routes') => json({'routes': routes}),
      ('POST', '/v1/me/routes') when full => json({'statusCode': 409, 'message': 'Saved route limit reached'}, 409),
      ('POST', '/v1/me/routes') => () {
        final body = bodies.last;
        final route = {'id': loop, ...body, 'road': body['road'], 'createdAt': '2026-12-16T04:00:00.000Z'};
        routes.insert(0, route);
        return json(route, 201);
      }(),
      ('DELETE', '/v1/me/routes/$loop' || '/v1/me/routes/$cafeRun') => () {
        routes.removeWhere((route) => request.url.path.endsWith(route['id'] as String));
        return http.Response('', 204);
      }(),
      ('GET', base) => json({'role': 'Member', 'ride': {'id': r, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null,
        'title': 'Lakeside Loop Ride', 'vehicleType': 'motorcycle', 'state': 'draft', 'createdAt': '2026-12-15T08:00:00.000Z',
        'startedAt': null, 'endedAt': null, 'joined': false, 'going': false, 'participantCount': 0}}),
      ('GET', '$base/participants') => json({'participants': [], 'others': 0, 'plannedBy': null}),
      ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 3,
        'destination': {'latitude': 23.9, 'longitude': 90.5, 'name': 'Lakeview Point'},
        'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125, 'name': 'Riverside Cafe'}],
        'road': {'mode': 'motorcycle', 'legs': [{'distanceMeters': 18420, 'points': points}]}}),
      _ => json({'statusCode': 404}, 404),
    };
  }));
}

Future<void> show(WidgetTester tester, ApiClient api, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(), home: screen)));
  await tester.pumpAndSettle();
}

void main() {
  test('a saved route reads its stops and road, and sums up its distance without inventing one', () {
    final route = SavedRoute.fromJson(saved(loop, 'Sunday Hills Loop'));
    expect(route.name, 'Sunday Hills Loop');
    expect(route.stops.map((stop) => stop.name), ['Riverside Cafe', 'Lakeview Point']);
    expect(route.road?.km, closeTo(18.42, 0.001));
    expect(route.createdAt, DateTime.utc(2026, 12, 15, 4));
    expect(savedRouteSummary(route), '2 stops · 18 km by road');
    expect(savedRouteSummary(SavedRoute.fromJson(saved(loop, 'Loop', road: false))), startsWith('2 stops · '));
    expect(savedRouteSummary(SavedRoute.fromJson(saved(loop, 'Loop', road: false))), endsWith(' km between stops'));
    expect(savedRouteSummary(SavedRoute(id: loop, name: 'Cafe', destination: cafe, breakpoints: const [], createdAt: DateTime.utc(2026))),
      '1 stop');
  });

  testWidgets('a rider saves a ride\'s route from its Route tab, named after the ride', (tester) async {
    final server = RouteServer();
    await show(tester, server.api(), RideScreen(community: Community(id: c, name: 'Mountain Riders', role: CommunityRole.member), rideId: r));
    await tester.tap(find.text('Route').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save route'));
    await tester.pumpAndSettle();
    expect(find.text('Only you see your saved routes. Use one when you plan a ride.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Lakeside Loop Ride');
    await tester.enterText(find.byType(TextField), '  Sunday Hills Loop ');
    await tester.tap(find.widgetWithText(FilledButton, 'Save route'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'POST /v1/me/routes');
    expect(server.bodies.last, {
      'name': 'Sunday Hills Loop',
      'destination': {'latitude': 23.9, 'longitude': 90.5, 'name': 'Lakeview Point'},
      'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125, 'name': 'Riverside Cafe'}],
      'road': {'mode': 'motorcycle', 'legs': [{'distanceMeters': 18420, 'points': points}]},
    });
    expect(find.text('Saved "Sunday Hills Loop" to your routes. Find it in Profile › Saved Routes.'), findsOneWidget);
  });

  testWidgets('a rider who keeps 50 routes is told to delete one first, and a blank name is refused', (tester) async {
    final server = RouteServer(full: true);
    await show(tester, server.api(), RideScreen(community: Community(id: c, name: 'Mountain Riders', role: CommunityRole.member), rideId: r));
    await tester.tap(find.text('Route').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save route'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.widgetWithText(FilledButton, 'Save route'));
    await tester.pumpAndSettle();
    expect(find.text('Give the route a name.'), findsOneWidget);
    expect(server.requests, isNot(contains('POST /v1/me/routes')));
    await tester.enterText(find.byType(TextField), 'One more');
    await tester.tap(find.widgetWithText(FilledButton, 'Save route'));
    await tester.pumpAndSettle();
    expect(find.text('You already keep 50 routes. Delete one in Profile › Saved Routes first.'), findsOneWidget);
  });

  testWidgets('Saved Routes lists the rider\'s routes newest first and deletes one after asking', (tester) async {
    final server = RouteServer(routes: [saved(loop, 'Sunday Hills Loop', createdAt: '2026-12-16T04:00:00.000Z'),
      saved(cafeRun, 'Cafe run', road: false)]);
    await show(tester, server.api(), const SavedRoutesScreen());
    expect(find.text('2 of 50 · Only you see these. Use one when you plan a ride.'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Sunday Hills Loop')).dy, lessThan(tester.getTopLeft(find.text('Cafe run')).dy));
    expect(find.text('2 stops · 18 km by road'), findsOneWidget);
    expect(find.text('To Lakeview Point · Saved Dec 16'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete Cafe run'));
    await tester.pumpAndSettle();
    // Design page 58: the route's name, what goes and what stays, Delete in soft red and Keep it as the way out.
    expect(find.text('Delete Cafe run?'), findsOneWidget);
    expect(find.text('It leaves your saved routes. Rides that already use it keep their route.'), findsOneWidget);
    final delete = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Delete'));
    expect(delete.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground);
    await tester.tap(find.widgetWithText(TextButton, 'Keep it'));
    await tester.pumpAndSettle();
    expect(server.requests, isNot(contains('DELETE /v1/me/routes/$cafeRun')));
    await tester.tap(find.byTooltip('Delete Cafe run'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(server.requests.last, 'DELETE /v1/me/routes/$cafeRun');
    expect(find.text('Cafe run'), findsNothing);
    expect(find.text('1 of 50 · Only you see these. Use one when you plan a ride.'), findsOneWidget);
  });

  testWidgets('with no saved routes, the list says how to save one', (tester) async {
    await show(tester, RouteServer().api(), const SavedRoutesScreen());
    expect(find.text('No saved routes yet'), findsOneWidget);
    expect(find.text('Open a ride, go to its Route tab and tap Save route. Then use it when you plan the next ride.'), findsOneWidget);
  });

  testWidgets('planning a ride on a saved route takes its stops and its road, after asking to replace stops', (tester) async {
    final server = RouteServer(routes: [saved(loop, 'Sunday Hills Loop')]);
    final draft = RouteDraft(destination: const RidePoint(24.0, 90.0));
    final road = RoadPlanner(draft: draft, mode: RoadMode.motorcycle);
    addTearDown(() { road.dispose(); draft.dispose(); });
    await show(tester, server.api(), Scaffold(body: SingleChildScrollView(child: RoutePlanner(draft: draft, road: road, offerSavedRoutes: true))));
    await tester.tap(find.text('Use a saved route'));
    await tester.pumpAndSettle();
    expect(find.text('2 stops · 18 km by road'), findsOneWidget);
    await tester.tap(find.text('Sunday Hills Loop'));
    await tester.pumpAndSettle();
    // Design page 30: a sheet that says what would be cleared, with Keep my stops as the way out.
    expect(find.text('Replace the stops you set?'), findsOneWidget);
    expect(find.text('"Sunday Hills Loop" has its own stops. Using it clears the destination you set.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Keep my stops'));
    await tester.pumpAndSettle();
    expect(draft.destination?.latitude, 24.0, reason: 'keeping the stops changes nothing');
    expect(draft.destination?.longitude, 90.0);
    expect(draft.breakpoints, isEmpty);
    await tester.tap(find.text('Use a saved route'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sunday Hills Loop'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Replace'));
    await tester.pumpAndSettle();
    expect(draft.destination?.name, 'Lakeview Point');
    expect(draft.breakpoints.map((stop) => stop.name), ['Riverside Cafe']);
    expect(road.road?.legs.single.distanceMeters, 18420);
    expect(road.status, RoadStatus.ready);
  });

  testWidgets('a planner without saved routes does not offer them', (tester) async {
    await show(tester, RouteServer().api(), Scaffold(body: SingleChildScrollView(child: RoutePlanner(draft: RouteDraft()))));
    expect(find.text('Use a saved route'), findsNothing);
  });
}
