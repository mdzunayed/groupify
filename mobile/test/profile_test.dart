import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/profile_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

ApiClient api(Map<String, Object?> profile) => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
    client: MockClient((request) async => switch ((request.method, request.url.path)) {
  ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
  ('GET', '/v1/me/profile') => json(profile, 200, {'etag': '"profile-1"'}),
  ('GET', '/v1/me/communities') => json({'communities': [], 'nextCursor': null}),
  ('GET', '/v1/me/rides') => json({'rides': [], 'nextCursor': null}),
  ('GET', '/v1/me/rides/history/stats') => json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null,
    'measuredRides': 0, 'totalDistanceMeters': 0}),
  _ => json({'statusCode': 404}, 404),
}));

Future<void> open(WidgetTester tester, Map<String, Object?> profile) async {
  await tester.binding.setSurfaceSize(const Size(430, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api(profile)), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: const Scaffold(body: ProfileScreen())))));
  await tester.pumpAndSettle();
}

void main() {
  test('the month a rider joined is read as the server sends it, and anything else is left out', () {
    expect(Profile.parseMonth('2024-01'), DateTime.utc(2024, 1));
    expect(Profile.parseMonth('2026-12'), DateTime.utc(2026, 12));
    for (final value in [null, 7, '', '2024-13', '2024-00', '2024-1', '2024-01-15', ' 2024-01']) {
      expect(Profile.parseMonth(value), isNull, reason: '$value');
    }
    expect(monthYear(DateTime.utc(2024, 1)), 'Jan 2024');
  });

  testWidgets('Profile says when the rider joined, as in the design, and keeps the vehicle on its own line', (tester) async {
    await open(tester, {'displayName': 'Zunayed Ahmed', 'riderType': 'motorcycle', 'vehicleDescription': 'Yamaha FZS',
      'memberSince': '2024-01'});
    expect(find.text('Zunayed Ahmed'), findsOneWidget);
    expect(find.text('Motorcycle rider · Joined Jan 2024'), findsOneWidget);
    expect(find.text('Yamaha FZS'), findsOneWidget);
  });

  testWidgets('without a joining month or a vehicle, Profile shows only the rider type', (tester) async {
    await open(tester, {'displayName': 'Zunayed Ahmed', 'riderType': 'bicycle', 'vehicleDescription': null});
    expect(find.text('Bicycle rider'), findsOneWidget);
    expect(find.textContaining(' · Joined'), findsNothing);
  });

  testWidgets('Help & Support opens from Profile and explains SOS honestly', (tester) async {
    await open(tester, {'displayName': 'Zunayed Ahmed', 'riderType': 'motorcycle', 'vehicleDescription': null});
    await tester.tap(find.text('Help & Support'));
    await tester.pumpAndSettle();
    expect(find.text('How Groupify works, and what it does with your location and SOS.'), findsOneWidget);
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SOS is not a call to emergency services.'), findsOneWidget);
    expect(find.textContaining("I'm safe · Cancel SOS"), findsOneWidget);
    // Help says how to invite riders and how to leave a community (ADR-085).
    await tester.tap(find.text('Start a community'));
    await tester.pumpAndSettle();
    expect(find.textContaining('choose Make public'), findsOneWidget);
    expect(find.textContaining('choose Invite riders'), findsOneWidget);
    await tester.tap(find.text('Find a community'));
    await tester.pumpAndSettle();
    expect(find.textContaining('choose Leave community'), findsOneWidget);
  });
}
