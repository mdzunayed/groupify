import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/member_pictures.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/ride_names.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/location_sharing.dart';
import 'package:groupify/live/ride_chat.dart';
import 'package:groupify/live/sos.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/ptt_screen.dart';
import 'package:groupify/screens/ride_chat_screen.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/member_avatar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const live = '22222222-2222-4222-8222-222222222222';
const done = '22222222-2222-4222-8222-222222222223';
const planned = '22222222-2222-4222-8222-222222222224';
const me = '33333333-3333-4333-8333-333333333333';
const leader = '44444444-4444-4444-8444-444444444444';
const tania = '55555555-5555-4555-8555-55555555abcd';
const nameless = '66666666-6666-4666-8666-66666666beef';
final digest = 'a' * 64;
final picture = Uint8List.fromList(base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> member(String id, String? name, String role, {String? photo}) =>
    {'accountId': id, 'displayName': name, 'role': role, 'photoDigest': photo};

Map<String, Object?> ride(String id, String state, {int count = 0, bool joined = false}) => {
  'id': id, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null, 'title': 'Sunday Hills Ride', 'vehicleType': 'motorcycle',
  'state': state, 'createdAt': '2026-12-15T08:00:00.000Z', 'startedAt': state == 'draft' ? null : '2026-12-15T09:00:00.000Z',
  'endedAt': state == 'completed' ? '2026-12-15T10:00:00.000Z' : null, 'joined': joined, 'participantCount': count,
};

/// Mountain Riders: Rohan (Leader, with a picture), this rider (Co-leader), Tania and a member without rider details,
/// over two pages. A live ride with Rohan, this rider and Tania; a finished ride one former member also took part in.
ApiClient api(List<String> calls) => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
  client: MockClient((request) async {
    calls.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
    final query = request.url.queryParameters;
    return switch ((request.method, request.url.path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
      ('GET', '/v1/communities/$c/members') when query['after'] == null => json({'members': [
        member(leader, 'Rohan M.', 'Leader', photo: digest), member(me, 'Zunayed', 'Co-leader'), member(tania, 'Tania A.', 'Member'),
      ], 'nextCursor': tania}),
      ('GET', '/v1/communities/$c/members') => json({'members': [member(nameless, null, 'Member')], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/members/$leader/photo') =>
        http.Response.bytes(picture, 200, headers: {'content-type': 'image/png'}),
      ('GET', '/v1/communities/$c/rides') => json({'role': 'Co-leader', 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/history') => json({'role': 'Co-leader', 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/history/stats') => json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null}),
      ('GET', '/v1/communities/$c/rides/$live') => json({'role': 'Co-leader', 'ride': ride(live, 'active', count: 3, joined: true)}),
      ('GET', '/v1/communities/$c/rides/$done') => json({'role': 'Co-leader', 'ride': ride(done, 'completed', count: 3)}),
      ('GET', '/v1/communities/$c/rides/$planned') => json({'role': 'Co-leader', 'ride': ride(planned, 'draft')}),
      ('GET', '/v1/communities/$c/rides/$live/participants') => json({'participants': [
        member(leader, 'Rohan M.', 'Leader', photo: digest), member(me, 'Zunayed', 'Co-leader'), member(tania, 'Tania A.', 'Member'),
      ], 'others': 0, 'plannedBy': member(leader, 'Rohan M.', 'Leader', photo: digest)}),
      ('GET', '/v1/communities/$c/rides/$done/participants') => json({'participants': [
        member(leader, 'Rohan M.', 'Leader', photo: digest), member(me, 'Zunayed', 'Co-leader'),
      ], 'others': 1, 'plannedBy': null}),
      ('GET', '/v1/communities/$c/rides/$planned/participants') =>
        json({'participants': [], 'others': 0, 'plannedBy': member(me, 'Zunayed', 'Co-leader')}),
      ('GET', '/v1/communities/$c/rides/$live/route' || '/v1/communities/$c/rides/$done/route' || '/v1/communities/$c/rides/$planned/route') =>
        json({'id': live, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
      ('GET', '/v1/communities/$c/rides/$live/emergencies/active') => json({'rideId': live, 'emergencies': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/$done/emergencies/history') => json({'rideId': done, 'emergencies': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/$live/messages') => json({'rideId': live, 'communityId': c, 'nextCursor': null, 'messages': [
        {'id': 'a1111111-1111-4111-8111-111111111111', 'sequence': '1', 'senderAccountId': tania, 'kind': 'text',
         'viewerRelation': 'recipient', 'body': 'Fuel stop in 10 minutes', 'createdAt': '2026-12-15T09:10:00.000Z'},
        {'id': 'a1111111-1111-4111-8111-111111111112', 'sequence': '2', 'senderAccountId': nameless, 'kind': 'text',
         'viewerRelation': 'recipient', 'body': 'Coming', 'createdAt': '2026-12-15T09:11:00.000Z'},
      ]}),
      ('POST', '/v1/communities/$c/rides/$live/messages/receipts') => json({'updated': 2}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

final community = Community(id: c, name: 'Mountain Riders', role: CommunityRole.coLeader, memberCount: 4);

Future<void> open(WidgetTester tester, ApiClient client, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

class StillSource implements PositionSource {
  @override
  bool get background => false;

  @override
  Future<PermissionResult> requestPermission() async => PermissionResult.granted;

  @override
  Stream<Fix> watch({bool saving = false}) => const Stream.empty();

  @override
  Future<Fix> current() async => Fix(latitude: 23.80, longitude: 90.40, accuracyM: 6, capturedAt: DateTime.now());
}

void main() {
  setUp(() { RideNames.clear(); clearMemberPictures(); });

  test('members are read with their own names, and riders without details keep a short label', () {
    final named = Member.fromJson(member(leader, 'Rohan M.', 'Leader', photo: digest));
    // A ride's planner comes with its participants, and may be missing.
    expect(RideRiders([], 0, plannedBy: named).plannedBy, same(named));
    expect([named.name, named.role, named.photoDigest], ['Rohan M.', CommunityRole.leader, digest]);
    final unnamed = Member.fromJson(member(nameless, null, 'Member'));
    expect([unnamed.name, unnamed.photoDigest], ['Rider ·beef', null]);
  });

  test('ride names are remembered after a rider leaves, and a failed refresh keeps them', () async {
    var riders = [member(tania, 'Tania A.', 'Member')];
    var fail = false;
    var requests = 0;
    final client = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      requests++;
      if (fail) return json({'statusCode': 503}, 503);
      return json({'participants': riders, 'others': 0});
    }));
    final names = RideNames.of(live);
    expect(identical(names, RideNames.of(live)), isTrue);
    expect(names.name(tania), 'Rider ·abcd');
    // Screens opened together share one request.
    await Future.wait([names.refresh(client, c, live), names.refresh(client, c, live)]);
    expect(requests, 1);
    expect(names.name(tania), 'Tania A.');
    riders = [];
    await names.refresh(client, c, live);
    expect(names.latest!.participants, isEmpty);
    expect(names.name(tania), 'Tania A.');
    fail = true;
    await names.refresh(client, c, live);
    expect(names.latest!.participants, isEmpty);
    expect(names.name(tania), 'Tania A.');
  });

  testWidgets('a community lists its members by role with their pictures, a page at a time', (tester) async {
    final calls = <String>[];
    await open(tester, api(calls), CommunityScreen(community: community));
    await tester.tap(find.text('Members (4)'));
    await tester.pumpAndSettle();
    expect(find.text('Rohan M.'), findsOneWidget);
    expect(find.text('Zunayed (you)'), findsOneWidget);
    expect(find.text('Tania A.'), findsOneWidget);
    expect(find.text('Co-leader'), findsOneWidget);
    expect(find.bySemanticsLabel('Rohan M., Leader'), findsOneWidget);
    // Only the Leader has a picture; the others show their initials.
    final avatars = tester.widgetList<CircleAvatar>(find.byType(CircleAvatar)).toList();
    expect(avatars.where((avatar) => avatar.foregroundImage != null), hasLength(1));
    expect(find.text('TA'), findsOneWidget);

    await tester.tap(find.text('More members'));
    await tester.pumpAndSettle();
    expect(calls, contains('GET /v1/communities/$c/members?after=$tania'));
    expect(find.text('Rider ·beef'), findsOneWidget);
    expect(find.text('More members'), findsNothing);
    expect(find.textContaining('shown only to members of this community'), findsOneWidget);

    // A picture is fetched once, however often it is shown.
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Members (4)'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.endsWith('/photo')), hasLength(1));
  });

  testWidgets('Ride Details names who is on a live ride, and keeps ride activity on the overview', (tester) async {
    await open(tester, api([]), RideScreen(community: community, rideId: live));
    expect(find.text('Ride Activity'), findsOneWidget);
    expect(find.text('Ride started'), findsOneWidget);
    // The rider who planned the ride leads it: first in the formation with the gold crown, and named under it (page 25).
    expect(find.text('3 riders joined. Rohan M. is leading.'), findsOneWidget);
    final formation = find.bySemanticsLabel(RegExp(r'^Formation: Rohan M\., '));
    expect(formation, findsOneWidget);
    expect(find.descendant(of: formation, matching: find.byType(Crown)), findsOneWidget);
    expect(find.text('Your Community'), findsOneWidget);
    await tester.tap(find.text('Participants (3)'));
    await tester.pumpAndSettle();
    expect(find.text('Rohan M.'), findsOneWidget);
    expect(find.text('Zunayed (you)'), findsOneWidget);
    expect(find.text('Tania A.'), findsOneWidget);
    expect(find.text('Riders on the ride now, leaders first.'), findsOneWidget);
  });

  testWidgets('a finished ride counts riders who are no longer members without naming them', (tester) async {
    await open(tester, api([]), RideScreen(community: community, rideId: done));
    // Its planner has left the community, so nobody is named as its leader.
    expect(find.text('3 riders joined.'), findsOneWidget);
    expect(find.textContaining('leads this ride'), findsNothing);
    expect(find.textContaining('is leading'), findsNothing);
    await tester.tap(find.text('Participants (3)'));
    await tester.pumpAndSettle();
    expect(find.text('Rohan M.'), findsOneWidget);
    expect(find.text('1 more rider took part who is no longer in this community.'), findsOneWidget);
  });

  testWidgets('a planned ride shows who will lead it, and nobody is going yet', (tester) async {
    await open(tester, api([]), RideScreen(community: community, rideId: planned));
    expect(find.text('Nobody is going yet. You lead this ride.'), findsOneWidget);
    await tester.tap(find.text('Participants'));
    await tester.pumpAndSettle();
    expect(find.text('Nobody is going yet'), findsOneWidget);
  });

  testWidgets('push-to-talk says how many riders are on the ride, as design 11 does', (tester) async {
    await open(tester, api([]), const PttScreen(communityId: c, rideId: live, rideTitle: 'Sunday Hills Ride',
      role: CommunityRole.coLeader, interval: Duration(hours: 1)));
    expect(find.text('Sunday Hills Ride · 3 riders'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('the live ride lists riders by name, and chat names who wrote', (tester) async {
    final client = api([]);
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
      home: LiveRideScreen(community: community, rideId: live, positionSource: StillSource(), sosStore: MemorySosStore()))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Participants (3)'));
    await tester.pumpAndSettle();
    expect(find.text('On this ride'), findsOneWidget);
    expect(find.text('Rohan M.'), findsOneWidget);
    expect(find.text('Tania A.'), findsOneWidget);
    // This rider is the "You" row, not listed again.
    expect(find.text('Zunayed'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    final room = RideChat(api: client, communityId: c, rideId: live);
    await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
      home: RideChatScreen(chat: room, rideTitle: 'Sunday Hills Ride', canAnnounce: false))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tania A. · '), findsOneWidget);
    // Someone the ride list never named keeps their short label.
    expect(find.textContaining('Rider ·beef · '), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
