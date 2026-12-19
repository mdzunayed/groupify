import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const city = '55555555-5555-4555-8555-555555555555';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> planned(String id, String title, String community, String name) => {
  'ride': {'id': id, 'communityId': community, 'mode': 'scheduled', 'scheduledFor': '2030-01-26T07:00:00.000Z', 'title': title,
    'vehicleType': 'motorcycle', 'state': 'draft', 'createdAt': '2026-12-15T08:00:00.000Z', 'startedAt': null, 'endedAt': null,
    'joined': false, 'going': false, 'participantCount': 0},
  'community': {'id': community, 'name': name, 'role': 'Member'},
};

void main() {
  testWidgets('Rides lists rides from every community in one list and shows more on request', (tester) async {
    final requests = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      requests.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
      return switch ((request.method, request.url.path, request.url.query)) {
        ('POST', '/v1/accounts/bootstrap', _) => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
        ('GET', '/v1/me/communities', _) => json({'communities': [
          {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248},
          {'id': city, 'name': 'City Cyclists', 'role': 'Member', 'memberCount': 3},
        ], 'nextCursor': null}),
        ('GET', '/v1/me/rides', '') => json({'rides': [planned('r1', 'Hilltop Sunrise Ride', mountain, 'Mountain Riders')], 'nextCursor': 'r1'}),
        // The second page repeats a ride that moved between pages; it is shown once.
        ('GET', '/v1/me/rides', 'after=r1') => json({'rides': [planned('r1', 'Hilltop Sunrise Ride', mountain, 'Mountain Riders'),
          planned('r2', 'Riverside Cycle', city, 'City Cyclists')], 'nextCursor': null}),
        ('GET', '/v1/me/rides/history', _) => json({'rides': [], 'nextCursor': null}),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(),
      home: ShellScope(select: (_, {rides}) {}, child: const Scaffold(body: RidesScreen())))));
    await tester.pumpAndSettle();

    // No request per community: the rider's own lists cover them all (ADR-080).
    expect(requests.where((r) => r.contains('/v1/communities/')), isEmpty);
    expect(find.text('Hilltop Sunrise Ride'), findsOneWidget);
    expect(find.text('Riverside Cycle'), findsNothing);

    await tester.tap(find.text('Show more rides'));
    await tester.pumpAndSettle();
    expect(find.text('Hilltop Sunrise Ride'), findsOneWidget);
    expect(find.text('Riverside Cycle'), findsOneWidget);
    expect(find.text('Show more rides'), findsNothing);

    // Past has no more pages, so it offers none.
    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    expect(find.text('Show more past rides'), findsNothing);
  });
}
