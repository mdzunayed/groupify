import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/profile_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const city = '55555555-5555-4555-8555-555555555555';

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

Map<String, Object?> entry(String id, String community, {int? distance}) => {
  'ride': {'id': id, 'communityId': community, 'mode': 'immediate', 'scheduledFor': null, 'title': 'Lakeside Loop Ride',
    'vehicleType': 'motorcycle', 'state': 'completed', 'createdAt': '2026-12-15T08:00:00.000Z', 'startedAt': '2026-12-15T09:00:00.000Z',
    'endedAt': '2026-12-15T10:20:00.000Z', 'joined': false, 'going': false, 'participantCount': 12},
  'durationSeconds': 4800, 'destination': null, 'breakpointCount': 0, 'distanceMeters': distance,
};

Map<String, Object?> stats(int completed, int measured, int metres) =>
    {'completedRides': completed, 'totalDurationSeconds': 0, 'latestRideAt': null, 'measuredRides': measured, 'totalDistanceMeters': metres};

/// Two communities: Mountain Riders with two finished rides, one measured (42.3 km); City Cyclists with one measured ride.
ApiClient api({required Map<String, Object?> mountainStats, required Map<String, Object?> cityStats}) => ApiClient(
  baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async => switch ((request.method, request.url.path)) {
    ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
    ('GET', '/v1/me/profile') => json({'displayName': 'Zunayed', 'riderType': 'motorcycle', 'vehicleDescription': null}, 200,
      {'etag': '"profile-1"'}),
    ('GET', '/v1/me/communities') => json({'communities': [
      {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248},
      {'id': city, 'name': 'City Cyclists', 'role': 'Leader', 'memberCount': 3},
    ], 'nextCursor': null}),
    ('GET', '/v1/communities/$mountain/rides' || '/v1/communities/$city/rides') => json({'role': 'Member', 'rides': [], 'nextCursor': null}),
    ('GET', '/v1/communities/$mountain/rides/history') => json({'role': 'Member', 'rides': [
      entry('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', mountain, distance: 42300), entry('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2', mountain),
    ], 'nextCursor': null}),
    ('GET', '/v1/communities/$city/rides/history') => json({'role': 'Leader', 'rides': [], 'nextCursor': null}),
    ('GET', '/v1/communities/$mountain/rides/history/stats') => json(mountainStats),
    ('GET', '/v1/communities/$city/rides/history/stats') => json(cityStats),
    _ => json({'statusCode': 404}, 404),
  }));

Future<void> open(WidgetTester tester, ApiClient client, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

void main() {
  test('totals read as in the design, and a ride without a distance keeps none', () {
    expect(kmTotal(0), '0.0');
    expect(kmTotal(4230), '4.2');
    expect(kmTotal(42300), '42');
    expect(kmTotal(1260400), '1,260');
    expect(kmTotal(12345678), '12,346');
    expect(RideHistoryEntry.fromJson(entry('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', mountain, distance: 42300)).distanceMeters, 42300);
    expect(RideHistoryEntry.fromJson(entry('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1', mountain)).distanceMeters, isNull);
  });

  testWidgets('Profile adds up the distance riders recorded, and says which rides it covers', (tester) async {
    await open(tester, api(mountainStats: stats(2, 1, 42300), cityStats: stats(1, 1, 18000)), const ProfileScreen());
    expect(find.text('60'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Distance counts the 2 of 3 rides where you shared your location.'), findsOneWidget);
  });

  testWidgets('with no distance recorded, Profile shows "—" rather than 0 km', (tester) async {
    await open(tester, api(mountainStats: stats(2, 0, 0), cityStats: stats(0, 0, 0)), const ProfileScreen());
    expect(find.text('—'), findsOneWidget);
    expect(find.text('Distance counts the location you share on rides.'), findsOneWidget);
  });

  testWidgets('past ride cards show the distance when it was recorded', (tester) async {
    await open(tester, api(mountainStats: stats(2, 1, 42300), cityStats: stats(0, 0, 0)), const RidesScreen());
    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    expect(find.text('Dec 15 · 1h 20m · 42 km'), findsOneWidget);
    expect(find.text('Dec 15 · 1h 20m'), findsOneWidget);
    expect(find.text('12 joined · Mountain Riders'), findsNWidgets(2));
  });
}
