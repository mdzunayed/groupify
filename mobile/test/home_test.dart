import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/home_screen.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const lakeside = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
const hilltop = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

Map<String, Object?> ride(String id, String state, {String? title, bool joined = false, int? count}) => {
  'id': id, 'communityId': mountain, 'mode': 'immediate', 'scheduledFor': null, 'title': title, 'vehicleType': 'motorcycle',
  'state': state, 'createdAt': '2026-12-15T08:00:00.000Z', 'startedAt': state == 'draft' ? null : '2026-12-15T09:00:00.000Z',
  'endedAt': null, 'joined': joined, 'participantCount': ?count,
};

/// Mountain Riders with [rides]; every request path is kept in [requests]. [profileName] is the rider's saved profile
/// name (none saved without it); [communitiesStatus] other than 200 makes the community list fail.
ApiClient api(List<Map<String, Object?>> rides, List<String> requests, {String? profileName, int communitiesStatus = 200}) =>
    ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests.add(request.url.path);
    return switch ((request.method, request.url.path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
      ('GET', '/v1/me/profile') when profileName != null => json({'displayName': profileName, 'riderType': 'motorcycle',
        'vehicleDescription': null}, 200, {'etag': '"profile-1"'}),
      ('GET', '/v1/me/communities') when communitiesStatus != 200 => json({'statusCode': communitiesStatus}, communitiesStatus),
      ('GET', '/v1/me/communities') => json({'communities': [
        {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248},
      ], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/rides') => json({'role': 'Member', 'rides': rides, 'nextCursor': null}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

Future<List<String>> open(WidgetTester tester, List<Map<String, Object?>> rides, {String? profileName, int communitiesStatus = 200}) async {
  final requests = <String>[];
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final auth = AuthController(api: api(rides, requests, profileName: profileName, communitiesStatus: communitiesStatus))
    ..account = Account(accountId: '33333333-3333-4333-8333-333333333333', username: 'test', displayName: 'test');
  await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: const Scaffold(body: HomeScreen())))));
  await tester.pumpAndSettle();
  return requests;
}

void main() {
  testWidgets('without a live ride, PTT and SOS look ready and a tap says what they need', (tester) async {
    await open(tester, [ride(hilltop, 'draft', title: 'Hilltop Sunrise')]);
    expect(find.textContaining('turn on when you join'), findsNothing);
    expect(find.byType(Opacity), findsNothing);

    await tester.tap(find.bySemanticsLabel('PTT'));
    await tester.pump();
    expect(find.text('Push-to-talk works during a live ride you have joined.'), findsOneWidget);
    expect(find.text('Rides'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('SOS'));
    await tester.pump();
    expect(find.text('SOS works during a live ride you have joined. In an emergency, call your local emergency number.'), findsOneWidget);
  });

  testWidgets('a live ride the rider has not joined is offered from PTT', (tester) async {
    await open(tester, [ride(lakeside, 'active', title: 'Lakeside Loop Ride', count: 18)]);
    await tester.tap(find.bySemanticsLabel('PTT'));
    await tester.pump();
    expect(find.text('Push-to-talk works once you join a live ride. Lakeside Loop Ride is live now.'), findsOneWidget);
    expect(find.text('Open ride'), findsOneWidget);
  });

  testWidgets('activity names the ride, and the map shows no riders outside a live ride', (tester) async {
    await open(tester, [ride(hilltop, 'draft', title: 'Hilltop Sunrise')]);
    expect(find.text('New ride planned: Hilltop Sunrise'), findsOneWidget);
    // The activity card, and the upcoming card naming its community while nobody is going.
    expect(find.text('Mountain Riders'), findsNWidgets(2));
    expect(find.text('Riders appear during a live ride'), findsOneWidget);
    expect(find.byIcon(Icons.navigation), findsNothing);
  });

  testWidgets('on a joined live ride the map marks the rider but loads nobody else (ADR-033)', (tester) async {
    final requests = await open(tester, [ride(lakeside, 'active', title: 'Lakeside Loop Ride', joined: true, count: 18)]);
    expect(find.byIcon(Icons.navigation), findsOneWidget);
    expect(find.text('Tap to see riders on your ride'), findsOneWidget);
    expect(find.text('Riders appear during a live ride'), findsNothing);
    expect(requests.where((path) => path.endsWith('/locations')), isEmpty);
    expect(find.text('You and 17 others joined'), findsOneWidget);
  });

  testWidgets('the greeting uses the first word of the profile name', (tester) async {
    await open(tester, [], profileName: 'Zunayed Rahman');
    expect(find.text('Zunayed 👋'), findsOneWidget);
  });

  testWidgets('the greeting uses the sign-in name when no profile is saved', (tester) async {
    await open(tester, []);
    expect(find.text('test 👋'), findsOneWidget);
  });

  testWidgets('when the rides cannot be read, each section says so with Retry and the greeting keeps the profile name', (tester) async {
    await open(tester, [], profileName: 'Zunayed', communitiesStatus: 503);
    expect(find.text('Zunayed 👋'), findsOneWidget);
    expect(find.text('Rides unavailable'), findsOneWidget);
    expect(find.text('Activity unavailable'), findsOneWidget);
    expect(find.textContaining('once your rides load'), findsNothing);
    expect(find.text('Retry'), findsNWidgets(2));
  });

  testWidgets('a profile that fails to load is shown as not synced, and Retry reads it again', (tester) async {
    var profileStatus = 503;
    final requests = <String>[];
    final client = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      requests.add(request.url.path);
      if (request.url.path == '/v1/me/profile') {
        return profileStatus == 200
            ? json({'displayName': 'Zunayd Ahmed', 'riderType': 'motorcycle', 'vehicleDescription': null}, 200, {'etag': '"profile-1"'})
            : json({'statusCode': profileStatus}, profileStatus);
      }
      return switch (request.url.path) {
        '/v1/accounts/bootstrap' => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
        '/v1/me/communities' => json({'communities': [{'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248}],
          'nextCursor': null}),
        '/v1/communities/$mountain/rides' => json({'role': 'Member', 'rides': [], 'nextCursor': null}),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = AuthController(api: client)
      ..account = Account(accountId: '33333333-3333-4333-8333-333333333333', username: 'zun', displayName: 'Zun');
    await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(),
      home: ShellScope(select: (_, {rides}) {}, child: const Scaffold(body: HomeScreen())))));
    await tester.pumpAndSettle();

    // The signed-in account's own name, marked as not the synced profile.
    expect(find.text('Zun 👋'), findsOneWidget);
    expect(find.text('Profile not synced'), findsOneWidget);
    expect(find.text('No rides planned yet'), findsOneWidget);

    profileStatus = 200;
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Zunayd 👋'), findsOneWidget);
    expect(find.text('Profile not synced'), findsNothing);
  });

  testWidgets('on a joined live ride, SOS and PTT open that ride and send nothing from Home', (tester) async {
    for (final (label, sos) in [('SOS', true), ('PTT', false)]) {
      final requests = await open(tester, [ride(lakeside, 'active', title: 'Lakeside Loop Ride', joined: true, count: 18)]);
      await tester.tap(find.bySemanticsLabel(label));
      await tester.pumpAndSettle();
      final live = tester.widget<LiveRideScreen>(find.byType(LiveRideScreen));
      expect(live.rideId, lakeside);
      expect((live.openSos, live.openPtt), (sos, !sos));
      expect(requests.where((path) => path.endsWith('/emergencies') || path.contains('/speaker/')), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });
}
