import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const leaderId = '22222222-2222-4222-8222-222222222222';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> announcement(String id, String title, {String body = 'Route, timing and meetup point inside.',
    String? name = 'Rahim', String? role = 'Leader', String at = '2026-01-24T04:00:00.000Z'}) =>
  {'id': id, 'title': title, 'body': body, 'createdAt': at, 'author': {'accountId': leaderId, 'displayName': name, 'role': role}};

String id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

/// A fake service: [pages] are the announcement pages by cursor; posts are recorded and answered by [answer].
ApiClient api({String role = 'Member', Map<String?, Map<String, Object?>> pages = const {}, List<Map<String, dynamic>>? posts,
    Future<http.Response> Function(Map<String, dynamic> body)? answer}) =>
  ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'GET' && path == '/v1/communities/$c/announcements') {
      return json(pages[request.url.queryParameters['after']] ?? {'announcements': [], 'nextCursor': null});
    }
    if (request.method == 'POST' && path == '/v1/communities/$c/announcements') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      posts?.add(body);
      return answer != null ? answer(body)
          : json(announcement(id(99), body['title'] as String, body: body['body'] as String, name: 'Karim', role: 'Co-leader'), 201);
    }
    return switch ((request.method, path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
      ('GET', '/v1/communities/$c/rides') => json({'role': role, 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/history') => json({'role': role, 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$c/rides/history/stats') => json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null}),
      ('GET', '/v1/communities/$c/members') => json({'members': [], 'nextCursor': null}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

Future<void> open(WidgetTester tester, ApiClient client, CommunityRole role) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: CommunityScreen(community: Community(id: c, name: 'Mountain Riders', role: role))))));
  await tester.pumpAndSettle();
}

Future<void> compose(WidgetTester tester, String title, String body) async {
  await tester.enterText(find.widgetWithText(TextField, 'Title'), title);
  await tester.enterText(find.widgetWithText(TextField, 'Announcement'), body);
  await tester.pump();
}

void main() {
  test('an announcement names its author while they are a member, and says so when they are not', () {
    final named = Announcement.fromJson(announcement(id(1), 'Hilltop Sunrise Ride'));
    expect((named.title, named.authorName, named.authorRole, named.byline), ('Hilltop Sunrise Ride', 'Rahim', CommunityRole.leader, 'Rahim · Leader'));
    expect(Announcement.fromJson(announcement(id(1), 'x', name: null, role: 'Co-leader')).byline, 'Co-leader');
    expect(Announcement.fromJson(announcement(id(1), 'x', name: null, role: null)).byline, 'Former member');
    expect(() => Announcement.fromJson(announcement(id(1), 'x', role: 'Admin')), throwsFormatException);
  });

  testWidgets('members read the latest announcement on the overview and every announcement on its tab', (tester) async {
    final first = [for (var n = 1; n <= 20; n++) announcement(id(n), 'Notice $n')];
    await open(tester, api(pages: {
      null: {'announcements': [announcement(id(0), 'Hilltop Sunrise Ride'), ...first.skip(1)], 'nextCursor': id(20)},
      id(20): {'announcements': [announcement(id(21), 'Old news', name: null, role: null)], 'nextCursor': null},
    }), CommunityRole.member);

    // Overview: the newest one, as in design 06.
    expect(find.text('Hilltop Sunrise Ride'), findsOneWidget);
    expect(find.text('Jan 24 · Rahim · Leader'), findsOneWidget);
    expect(find.text('Notice 2'), findsNothing);
    // Members cannot post.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Post an announcement'), findsNothing);
    await tester.tapAt(const Offset(10, 700));
    await tester.pumpAndSettle();

    await tester.tap(find.text('View All').first);
    await tester.pumpAndSettle();
    expect(find.text('Post Announcement'), findsNothing);
    expect(find.text('Notice 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Older announcements'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Older announcements'));
    await tester.pumpAndSettle();
    expect(find.text('Old news', skipOffstage: false), findsOneWidget);
    expect(find.text('Jan 24 · Former member', skipOffstage: false), findsOneWidget);
    expect(find.text('Older announcements', skipOffstage: false), findsNothing);
  });

  testWidgets('members see an honest empty state when nothing has been posted', (tester) async {
    await open(tester, api(), CommunityRole.member);
    expect(find.text('No announcements yet'), findsOneWidget);
    expect(find.text('News from your leaders shows up here.'), findsOneWidget);
  });

  testWidgets('a co-leader posts an announcement that tops the list', (tester) async {
    final posts = <Map<String, dynamic>>[];
    await open(tester, api(role: 'Co-leader', posts: posts), CommunityRole.coLeader);
    expect(find.text('Post news for everyone in this community.'), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post an announcement'));
    await tester.pumpAndSettle();
    expect(find.text('Every member of this community can read it.'), findsOneWidget);

    // Nothing to post yet, and too long cannot be sent.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Post')).onPressed, isNull);
    await compose(tester, 'Rain plan', 'x' * 1001);
    expect(find.text('1001 / 1000'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Post')).onPressed, isNull);

    await compose(tester, '  Rain plan ', 'If it rains we ride on Monday.');
    await tester.tap(find.widgetWithText(FilledButton, 'Post'));
    await tester.pumpAndSettle();
    expect(posts.single['title'], 'Rain plan');
    expect(posts.single['body'], 'If it rains we ride on Monday.');
    expect(posts.single['requestKey'], matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(find.text('Announcement posted.'), findsOneWidget);
    // The tab opens with the new announcement on top.
    expect(find.text('Rain plan'), findsOneWidget);
    expect(find.text('Jan 24 · Karim · Co-leader'), findsOneWidget);
    expect(find.text('Post Announcement'), findsOneWidget);
  });

  testWidgets('trying again after a lost reply reuses the key, and changed text gets a new one', (tester) async {
    final posts = <Map<String, dynamic>>[];
    var fail = 2;
    await open(tester, api(role: 'Leader', posts: posts, answer: (body) async {
      if (fail-- > 0) throw http.ClientException('lost');
      return json(announcement(id(99), body['title'] as String, body: body['body'] as String), 201);
    }), CommunityRole.leader);
    await tester.tap(find.widgetWithText(TextButton, 'Post'));
    await tester.pumpAndSettle();
    await compose(tester, 'Meetup', 'Gate 2 at 7.');
    await tester.tap(find.widgetWithText(FilledButton, 'Post'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Post'));
    await tester.pumpAndSettle();
    expect(posts[1]['requestKey'], posts[0]['requestKey']);

    await compose(tester, 'Meetup', 'Gate 3 at 7.');
    await tester.tap(find.widgetWithText(FilledButton, 'Post'));
    await tester.pumpAndSettle();
    expect(posts[2]['requestKey'], isNot(posts[0]['requestKey']));
    expect(find.text('Announcement posted.'), findsOneWidget);
  });

  testWidgets('a member whose role changed is told only leaders can post', (tester) async {
    await open(tester, api(role: 'Co-leader', answer: (_) async => json({'statusCode': 403}, 403)), CommunityRole.coLeader);
    await tester.ensureVisible(find.text('Announcements').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Announcements').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post Announcement'));
    await tester.pumpAndSettle();
    await compose(tester, 'Meetup', 'Gate 2 at 7.');
    await tester.tap(find.widgetWithText(FilledButton, 'Post'));
    await tester.pumpAndSettle();
    expect(find.text('Only Leaders and Co-leaders can post announcements.'), findsOneWidget);
  });
}
