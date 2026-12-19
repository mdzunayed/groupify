import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/groups_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mine = '11111111-1111-4111-8111-111111111111';
const night = '22222222-2222-4222-8222-222222222222';
const hill = '44444444-4444-4444-8444-444444444444';
const later = '55555555-5555-4555-8555-555555555555';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> found(String id, String name, int count, [String? description]) =>
    {'id': id, 'name': name, 'description': description, 'memberCount': count};

/// A rider in one community of their own, with Discover offering two public communities and a second page with one more.
class Server {
  Server({this.joinStatus = 200, this.visibilityStatus = 200, this.role = 'Leader', this.visibility = 'private'});
  final int joinStatus;
  final int visibilityStatus;
  final String role;
  String visibility;
  final searches = <Map<String, String>>[];
  final joins = <String>[];
  final visibilityPuts = <Object?>[];

  ApiClient client() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/v1/discover/communities') {
      searches.add(request.url.queryParameters);
      final q = request.url.queryParameters['q'];
      if (request.url.queryParameters['after'] == hill) {
        return json({'communities': [found(later, 'Late Night Cyclists', 4)], 'nextCursor': null});
      }
      final all = [found(night, 'Dhaka Night Riders', 12, 'Friday rides through the old city.'), found(hill, 'Hill Track Riders', 1)];
      final matching = q == null ? all : all.where((c) => (c['name'] as String).toLowerCase().contains(q.toLowerCase())).toList();
      return json({'communities': matching, 'nextCursor': q == null ? hill : null});
    }
    if (request.method == 'POST' && path == '/v1/communities/$night/join') {
      joins.add(night);
      if (joinStatus != 200) return json({'statusCode': joinStatus}, joinStatus);
      return json({'id': night, 'name': 'Dhaka Night Riders', 'role': 'Member', 'memberCount': 13,
        'description': 'Friday rides through the old city.', 'visibility': 'public'});
    }
    if (request.method == 'PUT' && path == '/v1/communities/$mine/visibility') {
      final value = (jsonDecode(request.body) as Map)['visibility'];
      visibilityPuts.add(value);
      if (visibilityStatus != 200) return json({'statusCode': visibilityStatus}, visibilityStatus);
      visibility = value as String;
      return json({'id': mine, 'visibility': value});
    }
    return switch ((request.method, path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
      ('GET', '/v1/me/communities') => json({'communities': [
        {'id': mine, 'name': 'Mountain Riders', 'role': role, 'memberCount': 3, 'description': null, 'visibility': visibility},
      ], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/rides' || '/v1/communities/$night/rides') => json({'role': path.contains(mine) ? role : 'Member',
        'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/rides/history' || '/v1/communities/$night/rides/history') =>
        json({'role': 'Member', 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/rides/history/stats' || '/v1/communities/$night/rides/history/stats') =>
        json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null}),
      ('GET', '/v1/communities/$mine/members' || '/v1/communities/$night/members') => json({'members': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/announcements' || '/v1/communities/$night/announcements') =>
        json({'announcements': [], 'nextCursor': null}),
      _ => json({'statusCode': 404}, 404),
    };
  }));
}

Future<void> open(WidgetTester tester, Server server, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: server.client()), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

Future<void> openDiscover(WidgetTester tester, Server server) async {
  await open(tester, server, const GroupsScreen());
  await tester.tap(find.text('Discover'));
  await tester.pumpAndSettle();
}

void main() {
  test('visibility comes with the rider\'s communities and the header says it only when it is known', () {
    expect(Community.fromJson({'id': mine, 'name': 'M', 'role': 'Leader', 'visibility': 'public'}).visibility, CommunityVisibility.public);
    expect(Community.fromJson({'id': mine, 'name': 'M', 'role': 'Leader', 'visibility': 'private'}).visibility, CommunityVisibility.private);
    expect(Community.fromJson({'id': mine, 'name': 'M', 'role': 'Leader'}).visibility, isNull);
    final discovered = DiscoveredCommunity.fromJson(found(night, 'Dhaka Night Riders', 12));
    expect((discovered.name, discovered.memberCount, discovered.description), ('Dhaka Night Riders', 12, null));
    expect(communitySubtitle(CommunityVisibility.private, 248, CommunityRole.member), 'Private community · 248 members');
    expect(communitySubtitle(CommunityVisibility.public, 1, CommunityRole.member), 'Public community · 1 member');
    expect(communitySubtitle(null, 248, CommunityRole.member), '248 members');
    expect(communitySubtitle(null, null, CommunityRole.leader), 'Leader');
  });

  test('the client searches, pages, joins and sets visibility on the documented routes', () async {
    final server = Server();
    final api = server.client();
    expect((await api.discoverCommunities()).nextCursor, hill);
    expect((await api.discoverCommunities(search: '  night ', after: hill)).items.single.id, later);
    expect((await api.discoverCommunities(search: '   ')).items, hasLength(2));
    expect(server.searches, [{}, {'q': 'night', 'after': hill}, {}]);
    final joined = await api.joinCommunity(night);
    expect((joined.role, joined.memberCount, joined.visibility), (CommunityRole.member, 13, CommunityVisibility.public));
    expect(await api.setCommunityVisibility(mine, CommunityVisibility.public), CommunityVisibility.public);
    expect(server.visibilityPuts, ['public']);
  });

  testWidgets('Discover lists public communities with their member count and description, and pages', (tester) async {
    await openDiscover(tester, Server());
    expect(find.text('Dhaka Night Riders'), findsOneWidget);
    expect(find.text('Public · 12 members'), findsOneWidget);
    expect(find.text('Friday rides through the old city.'), findsOneWidget);
    expect(find.text('Public · 1 member'), findsOneWidget);
    expect(find.bySemanticsLabel('Join Dhaka Night Riders'), findsOneWidget);
    await tester.tap(find.text('More communities'));
    await tester.pumpAndSettle();
    expect(find.text('Late Night Cyclists'), findsOneWidget);
    expect(find.text('More communities'), findsNothing);
  });

  testWidgets('Discover searches on the server and says when nothing matches', (tester) async {
    final server = Server();
    await openDiscover(tester, server);
    await tester.enterText(find.widgetWithText(TextField, 'Search public communities'), ' hill ');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(server.searches.last, {'q': 'hill'});
    expect(find.text('Hill Track Riders'), findsOneWidget);
    expect(find.text('Dhaka Night Riders'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Search public communities'), 'xyz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('No public communities match “xyz”.'), findsOneWidget);
  });

  testWidgets('joining asks first, then opens the community, which joins the rider\'s list', (tester) async {
    final server = Server();
    await openDiscover(tester, server);
    await tester.tap(find.bySemanticsLabel('Join Dhaka Night Riders'));
    await tester.pumpAndSettle();
    expect(find.text('Join Dhaka Night Riders?'), findsOneWidget);
    expect(find.textContaining('Its members will see your name and picture'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.joins, isEmpty);

    await tester.tap(find.bySemanticsLabel('Join Dhaka Night Riders'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Join'));
    await tester.pumpAndSettle();
    expect(server.joins, [night]);
    expect(find.byType(CommunityScreen), findsOneWidget);
    expect(find.text('Public community · 13 members'), findsOneWidget);
    expect(find.text('Joined'), findsOneWidget);
    expect(find.text('You joined Dhaka Night Riders.'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('My Communities'), findsOneWidget);
    expect(find.bySemanticsLabel('Dhaka Night Riders, 13 members'), findsOneWidget);
    expect(find.bySemanticsLabel('Mountain Riders, 3 members'), findsOneWidget);
  });

  testWidgets('a community closed since the list loaded drops out with a plain message', (tester) async {
    await openDiscover(tester, Server(joinStatus: 404));
    await tester.tap(find.bySemanticsLabel('Join Dhaka Night Riders'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Join'));
    await tester.pumpAndSettle();
    expect(find.text('Dhaka Night Riders is no longer open to join.'), findsOneWidget);
    expect(find.text('Public · 12 members'), findsNothing);
    expect(find.byType(CommunityScreen), findsNothing);
  });

  testWidgets('the Leader makes the community public and private again; other roles do not see the switch', (tester) async {
    final server = Server();
    await open(tester, server, CommunityScreen(community: Community(id: mine, name: 'Mountain Riders', role: CommunityRole.leader,
      memberCount: 3, visibility: CommunityVisibility.private)));
    expect(find.text('Private community · 3 members'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make public'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Any rider on Groupify can find it on Discover'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Make public'));
    await tester.pumpAndSettle();
    expect(server.visibilityPuts, ['public']);
    expect(find.text('Public community · 3 members'), findsOneWidget);
    expect(find.text('Riders can now find and join Mountain Riders.'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make private'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Everyone who is a member now stays.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Make private'));
    await tester.pumpAndSettle();
    expect(server.visibilityPuts, ['public', 'private']);
    expect(find.text('Private community · 3 members'), findsOneWidget);
  });

  for (final role in [CommunityRole.coLeader, CommunityRole.member]) {
    testWidgets('a ${role.label} cannot change who can join', (tester) async {
      await open(tester, Server(role: role.label), CommunityScreen(community: Community(id: mine, name: 'Mountain Riders', role: role,
        memberCount: 3, visibility: CommunityVisibility.private)));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Make public'), findsNothing);
    });
  }

  testWidgets('a refused change keeps the old visibility and says why', (tester) async {
    final server = Server(visibilityStatus: 403);
    await open(tester, server, CommunityScreen(community: Community(id: mine, name: 'Mountain Riders', role: CommunityRole.leader,
      memberCount: 3, visibility: CommunityVisibility.private)));
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make public'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Make public'));
    await tester.pumpAndSettle();
    expect(find.text('Only the Leader can change who can join.'), findsOneWidget);
    expect(find.text('Private community · 3 members'), findsOneWidget);
  });
}
