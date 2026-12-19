import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/groups_screen.dart';
import 'package:groupify/screens/home_screen.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const city = '55555555-5555-4555-8555-555555555555';
const hills = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
const sunrise = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';
const planned = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3';
const lakeside = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> ride(String id, String community, String state,
    {String? title, bool joined = false, int? count, String started = '2026-12-15T09:00:00.000Z'}) => {
  'id': id, 'communityId': community, 'mode': 'immediate', 'scheduledFor': null, 'title': title, 'vehicleType': 'motorcycle',
  'state': state, 'createdAt': '2026-12-15T08:00:00.000Z', 'startedAt': state == 'draft' ? null : started,
  'endedAt': state == 'completed' ? '2026-12-15T10:20:00.000Z' : null, 'joined': joined, 'participantCount': ?count,
};

Map<String, Object?> activity(String id, String kind, String at, String community, String name, String? ride, String? title) => {
  'id': id, 'kind': kind, 'occurredAt': at, 'community': {'id': community, 'name': name, 'role': 'Member'},
  'ride': ride == null ? null : {'id': ride, 'title': title}, 'announcement': null, 'mine': false,
};

/// Two communities: Mountain Riders (248 members) with a live ride 18 riders joined, a planned ride and a completed ride
/// 12 riders took part in; City Cyclists (1 member) with a live ride the rider joined with two others.
ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
  return switch ((request.method, request.url.path)) {
    ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
    ('GET', '/v1/me/communities') => json({'communities': [
      {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248},
      {'id': city, 'name': 'City Cyclists', 'role': 'Leader', 'memberCount': 1},
    ], 'nextCursor': null}),
    // The rider's own lists across both communities (ADR-080): live rides, the latest started first, then planned ones.
    ('GET', '/v1/me/rides') => json({'rides': [
      {'ride': ride(sunrise, city, 'active', title: 'Riverside Cycle', joined: true, count: 3, started: '2026-12-15T09:30:00.000Z'),
        'community': {'id': city, 'name': 'City Cyclists', 'role': 'Leader'}},
      {'ride': ride(hills, mountain, 'active', title: 'Sunday Hills Ride', count: 18),
        'community': {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member'}},
      {'ride': ride(planned, mountain, 'draft', title: 'Hilltop Sunrise Ride', count: 0),
        'community': {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member'}},
    ], 'nextCursor': null}),
    ('GET', '/v1/me/rides/history') => json({'rides': [
      {'ride': ride(lakeside, mountain, 'completed', title: 'Lakeside Loop Ride', count: 12), 'durationSeconds': 4800,
        'destination': null, 'breakpointCount': 0, 'community': {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member'}},
    ], 'nextCursor': null}),
    // What happened across both communities, newest first (ADR-082).
    ('GET', '/v1/me/activity') => json({'activity': [
      activity('ride-ended-$lakeside', 'ride_ended', '2026-12-15T10:20:00.000Z', mountain, 'Mountain Riders', lakeside, 'Lakeside Loop Ride'),
      activity('ride-started-$sunrise', 'ride_started', '2026-12-15T09:30:00.000Z', city, 'City Cyclists', sunrise, 'Riverside Cycle'),
      activity('ride-started-$hills', 'ride_started', '2026-12-15T09:00:00.000Z', mountain, 'Mountain Riders', hills, 'Sunday Hills Ride'),
      activity('ride-created-$hills', 'ride_created', '2026-12-15T08:00:00.000Z', mountain, 'Mountain Riders', hills, 'Sunday Hills Ride'),
      activity('ride-created-$planned', 'ride_created', '2026-12-15T07:00:00.000Z', mountain, 'Mountain Riders', planned, 'Hilltop Sunrise Ride'),
    ], 'nextCursor': null}),
    ('GET', '/v1/communities/$mountain/rides') => json({'role': 'Member', 'rides': [
      ride(hills, mountain, 'active', title: 'Sunday Hills Ride', count: 18),
      ride(planned, mountain, 'draft', title: 'Hilltop Sunrise Ride', count: 0),
    ], 'nextCursor': null}),
    ('GET', '/v1/communities/$city/rides') => json({'role': 'Leader', 'rides': [
      ride(sunrise, city, 'active', title: 'Riverside Cycle', joined: true, count: 3, started: '2026-12-15T09:30:00.000Z'),
    ], 'nextCursor': null}),
    ('GET', '/v1/communities/$mountain/rides/history') => json({'role': 'Member', 'rides': [
      {'ride': ride(lakeside, mountain, 'completed', title: 'Lakeside Loop Ride', count: 12), 'durationSeconds': 4800,
        'destination': null, 'breakpointCount': 0},
    ], 'nextCursor': null}),
    ('GET', '/v1/communities/$city/rides/history') => json({'role': 'Leader', 'rides': [], 'nextCursor': null}),
    ('GET', '/v1/communities/$mountain/rides/$hills') => json({'role': 'Member', 'ride': ride(hills, mountain, 'active',
      title: 'Sunday Hills Ride', joined: true, count: 18)}),
    ('GET', '/v1/communities/$mountain/rides/$planned') => json({'role': 'Member', 'ride': ride(planned, mountain, 'draft',
      title: 'Hilltop Sunrise Ride', count: 0)}),
    ('GET', '/v1/communities/$mountain/rides/$hills/route' || '/v1/communities/$mountain/rides/$planned/route') =>
      json({'id': hills, 'communityId': mountain, 'revision': 0, 'destination': null, 'breakpoints': []}),
    _ => json({'statusCode': 404}, 404),
  };
}));

Future<void> open(WidgetTester tester, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api()), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

void main() {
  test('counts are read from the server and worded as in the designs', () {
    expect(Community.fromJson({'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248}).memberCount, 248);
    // A newly created community comes without a count.
    expect(Community.fromJson({'id': mountain, 'name': 'Mountain Riders', 'role': 'Leader'}).memberCount, isNull);
    String? joined(String state, {bool joined = false, int? count}) =>
        joinedText(Ride.fromJson(ride(hills, mountain, state, joined: joined, count: count)));
    expect(joined('active', count: 18), '18 joined');
    expect(joined('active', joined: true, count: 18), 'You and 17 others joined');
    expect(joined('active', joined: true, count: 2), 'You and 1 other joined');
    expect(joined('active', joined: true, count: 1), 'You joined');
    expect(joined('completed', count: 12), '12 joined');
    // Nobody can join a planned ride yet, so it has no count; nor does a ride the server sent none for.
    expect(joined('draft', count: 0), isNull);
    expect(joined('active'), isNull);
    expect(joined('active', joined: true), 'You joined');
    expect(joinedCount(Ride.fromJson(ride(hills, mountain, 'active', joined: true, count: 18))), '18 joined');
    expect(joinedCount(Ride.fromJson(ride(hills, mountain, 'draft', count: 0))), isNull);
    expect(members(1), '1 member');
    expect(members(248), '248 members');
  });

  testWidgets('Groups lists each community with its member count', (tester) async {
    await open(tester, const GroupsScreen());
    expect(find.text('248 members'), findsOneWidget);
    expect(find.text('1 member'), findsOneWidget);
    expect(find.bySemanticsLabel('Mountain Riders, 248 members'), findsOneWidget);
  });

  testWidgets('a community shows its member count under its name', (tester) async {
    await open(tester, CommunityScreen(community: Community(id: mountain, name: 'Mountain Riders', role: CommunityRole.member,
      memberCount: 248, visibility: CommunityVisibility.private)));
    expect(find.text('Private community · 248 members'), findsOneWidget);
  });

  testWidgets('ride cards say how many joined, and planned rides name their community', (tester) async {
    await open(tester, const RidesScreen());
    expect(find.text('18 joined · Mountain Riders'), findsOneWidget);
    // The rider joined this one: the card has a green tick and says so to screen readers.
    expect(find.text('3 joined · City Cyclists'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Riverside Cycle, .*, you joined, 3 joined · City Cyclists')), findsOneWidget);
    expect(find.text('Mountain Riders'), findsOneWidget);

    await tester.tap(find.text('Past'));
    await tester.pumpAndSettle();
    expect(find.text('12 joined · Mountain Riders'), findsOneWidget);
    expect(find.textContaining(duration(4800)), findsOneWidget);
  });

  testWidgets('Home shows how many joined the next ride', (tester) async {
    await open(tester, const HomeScreen());
    // The ride the rider joined started last, so it is the next one.
    expect(find.text('You and 2 others joined'), findsOneWidget);
  });

  testWidgets('Home names the rides in Community Activity and the live ride on its map card', (tester) async {
    await open(tester, const HomeScreen());
    expect(find.text('Ride started: Riverside Cycle'), findsOneWidget);
    // One line per ride, at its latest step: the started ride is not also listed as planned.
    expect(find.text('Ride started: Sunday Hills Ride'), findsOneWidget);
    expect(find.text('New ride planned: Sunday Hills Ride'), findsNothing);
    // Only the three latest rides show, so the older plan drops off.
    expect(find.text('Ride completed: Lakeside Loop Ride'), findsOneWidget);
    expect(find.text('New ride planned: Hilltop Sunrise Ride'), findsNothing);
    expect(find.text('Live · Riverside Cycle'), findsOneWidget);
    expect(find.text('Tap to see riders on the live map'), findsOneWidget);
    expect(find.textContaining('Scheduled ride'), findsNothing);
  });

  test('Community Activity never invents a name for an untitled ride', () {
    String text(String kind, String? title) => ActivityItem.fromJson(activity('ride-x', kind, '2026-12-15T07:00:00.000Z', mountain,
      'Mountain Riders', planned, title))!.text;
    expect(text('ride_created', null), 'New ride planned');
    expect(text('ride_created', '  '), 'New ride planned');
    expect(text('ride_started', null), 'A ride started');
    expect(text('ride_ended', null), 'A ride was completed');
    expect(text('ride_created', 'Hilltop Sunrise'), 'New ride planned: Hilltop Sunrise');
    expect(text('ride_ended', 'Lakeside Loop'), 'Ride completed: Lakeside Loop');
  });

  testWidgets('Home says when rides could not load, rather than showing none', (tester) async {
    final partial = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async =>
      switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
        ('GET', '/v1/me/communities') => json({'communities': [
          {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248}], 'nextCursor': null}),
        _ => json({'statusCode': 503, 'code': 'SERVICE_UNAVAILABLE', 'message': 'Unavailable'}, 503),
      }));
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: partial), child: MaterialApp(theme: buildTheme(),
      home: ShellScope(select: (_, {rides}) {}, child: const Scaffold(body: HomeScreen())))));
    await tester.pumpAndSettle();
    expect(find.text('Rides unavailable'), findsOneWidget);
    expect(find.text('No rides planned yet'), findsNothing);
  });

  testWidgets('Ride Details counts the participants of a live ride', (tester) async {
    await open(tester, RideScreen(community: Community(id: mountain, name: 'Mountain Riders', role: CommunityRole.member), rideId: hills));
    expect(find.text(' · 18 participants'), findsOneWidget);
  });

  testWidgets('Ride Details names the community of a planned ride, which nobody can join yet', (tester) async {
    await open(tester, RideScreen(community: Community(id: mountain, name: 'Mountain Riders', role: CommunityRole.member),
      rideId: planned));
    expect(find.text(' · Mountain Riders'), findsOneWidget);
    expect(find.textContaining('participant'), findsNothing);
  });
}
