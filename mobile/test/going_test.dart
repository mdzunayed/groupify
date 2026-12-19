import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/ride_names.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const planned = '22222222-2222-4222-8222-222222222224';
const me = '33333333-3333-4333-8333-333333333333';
const tania = '55555555-5555-4555-8555-55555555abcd';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> ride(String state, {int count = 0, bool going = false, bool joined = false}) => {
  'id': planned, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null, 'title': 'Hilltop Sunrise Ride', 'vehicleType': 'motorcycle',
  'state': state, 'createdAt': '2026-12-15T08:00:00.000Z', 'startedAt': state == 'draft' ? null : '2026-12-15T09:00:00.000Z',
  'endedAt': state == 'completed' ? '2026-12-15T10:00:00.000Z' : null, 'joined': joined, 'going': going, 'participantCount': count,
};

/// A planned ride in Mountain Riders that Tania is going to. This rider's answer is kept like the server would keep it.
class GoingServer {
  GoingServer({this.role = 'Member'});
  final String role;
  bool going = false;
  final requests = <String>[];

  List<Map<String, Object?>> get riders => [
    if (going) {'accountId': me, 'displayName': 'Zunayed', 'role': role, 'photoDigest': null},
    {'accountId': tania, 'displayName': 'Tania A.', 'role': 'Member', 'photoDigest': null},
  ];

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests.add('${request.method} ${request.url.path}');
    return switch ((request.method, request.url.path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
      ('GET', '/v1/me/communities') => json({'communities': [
        {'id': c, 'name': 'Mountain Riders', 'role': role, 'memberCount': 12}], 'nextCursor': null}),
      ('GET', '/v1/me/rides') => json({'rides': [{'ride': ride('draft', count: riders.length, going: going),
        'community': {'id': c, 'name': 'Mountain Riders', 'role': role}}], 'nextCursor': null}),
      ('GET', '/v1/me/rides/history') => json({'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides') => json({'role': role, 'rides': [ride('draft', count: riders.length, going: going)], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/history') => json({'role': role, 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/$planned') => json({'role': role, 'ride': ride('draft', count: riders.length, going: going)}),
      ('GET', '/v1/communities/$c/rides/$planned/participants') => json({'participants': riders, 'others': 0, 'plannedBy': null}),
      ('GET', '/v1/communities/$c/rides/$planned/route') =>
        json({'id': planned, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
      ('PUT' || 'DELETE', '/v1/communities/$c/rides/$planned/going') => () {
        going = request.method == 'PUT';
        return json({'id': planned, 'communityId': c, 'going': going, 'participantCount': riders.length});
      }(),
      _ => json({'statusCode': 404}, 404),
    };
  }));
}

/// Ride Details has its own scaffold, so its snack bars sit above its buttons as in the app; a tab sits in the shell's.
Future<void> open(WidgetTester tester, ApiClient client, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: screen is RideScreen ? screen : Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

final community = Community(id: c, name: 'Mountain Riders', role: CommunityRole.member, memberCount: 12);

void main() {
  setUp(RideNames.clear);

  test('a planned ride counts who is going, and says when the rider is one of them', () {
    String? count(int n, {bool going = false}) => joinedCount(Ride.fromJson(ride('draft', count: n, going: going)));
    String? text(int n, {bool going = false}) => joinedText(Ride.fromJson(ride('draft', count: n, going: going)));
    expect(count(0), isNull);
    expect(count(18), '18 going');
    expect(text(18), '18 going');
    expect(text(18, going: true), 'You and 17 others going');
    expect(text(2, going: true), 'You and 1 other going');
    expect(text(1, going: true), "You're going");
    // A live ride still counts who joined it.
    expect(joinedText(Ride.fromJson(ride('active', count: 3, joined: true))), 'You and 2 others joined');
    // An older server sends no answer, which reads as not going.
    final old = Map<String, Object?>.of(ride('draft'))..remove('going');
    expect(Ride.fromJson(old).going, isFalse);
    expect(Ride.fromJson(ride('draft', going: true)).yours, isTrue);
  });

  test('the answer is sent as PUT or DELETE and checked', () async {
    final server = GoingServer();
    final api = server.api();
    expect(await api.setGoing(c, planned, true), 2);
    expect(await api.setGoing(c, planned, false), 1);
    expect(server.requests, ['PUT /v1/communities/$c/rides/$planned/going', 'DELETE /v1/communities/$c/rides/$planned/going']);
  });

  testWidgets('a member says they are going from Ride Details, and can take it back', (tester) async {
    final server = GoingServer();
    await open(tester, server.api(), RideScreen(community: community, rideId: planned));
    expect(find.text('Planned'), findsOneWidget);
    expect(find.text(' · 1 participant'), findsOneWidget);
    expect(find.text('Participants (1)'), findsOneWidget);

    await tester.tap(find.text("I'm going"));
    await tester.pumpAndSettle();
    expect(server.going, isTrue);
    expect(find.text('Going'), findsOneWidget);
    expect(find.text(' · 2 participants'), findsOneWidget);
    expect(find.text("Can't make it"), findsOneWidget);
    await tester.tap(find.text('Participants (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Zunayed (you)'), findsOneWidget);
    expect(find.text('Tania A.'), findsOneWidget);
    expect(find.text('Riders going to this ride, leaders first.'), findsOneWidget);

    await tester.tap(find.text("Can't make it"));
    await tester.pumpAndSettle();
    expect(server.going, isFalse);
    expect(find.text('Zunayed (you)'), findsNothing);
    expect(find.text("I'm going"), findsOneWidget);
  });

  testWidgets('a leader can say they are going beside Start Ride', (tester) async {
    final server = GoingServer(role: 'Leader');
    await open(tester, server.api(), RideScreen(community: community, rideId: planned));
    expect(find.text('Start Ride'), findsOneWidget);
    await tester.tap(find.text("I'm going"));
    await tester.pumpAndSettle();
    expect(server.going, isTrue);
    expect(find.text('Start Ride'), findsOneWidget);
  });

  testWidgets('ride cards say how many are going, and My Rides lists the rides the rider is going to', (tester) async {
    final server = GoingServer()..going = true;
    await open(tester, server.api(), const RidesScreen());
    expect(find.text('2 going · Mountain Riders'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r"^Hilltop Sunrise Ride, .*, you're going, 2 going · Mountain Riders")), findsOneWidget);
    await tester.tap(find.text('My Rides'));
    await tester.pumpAndSettle();
    expect(find.text('2 going · Mountain Riders'), findsOneWidget);
  });
}
