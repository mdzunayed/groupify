import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/activity_seen.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/account_data.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/home_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const city = '55555555-5555-4555-8555-555555555555';
const me = '33333333-3333-4333-8333-333333333333';
const hills = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
const rain = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1';
const seenKey = 'groupify.activity.v1.$me.seen';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> rideItem(String kind, String ride, String? title, String at, {String community = mountain,
    String name = 'Mountain Riders', bool mine = false}) => {
  'id': 'ride-${kind.substring(5)}-$ride', 'kind': kind, 'occurredAt': at, 'community': {'id': community, 'name': name, 'role': 'Member'},
  'ride': {'id': ride, 'title': title}, 'announcement': null, 'mine': mine,
};

Map<String, Object?> announcementItem(String id, String title, String at, {bool mine = false}) => {
  'id': 'announcement-$id', 'kind': 'announcement', 'occurredAt': at,
  'community': {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member'},
  'ride': null, 'announcement': {'id': id, 'title': title}, 'mine': mine,
};

String ride(int n) => 'cccccccc-cccc-4ccc-8ccc-${n.toString().padLeft(12, '0')}';

/// A fake service for Home: [pages] are the activity pages by cursor; [activityStatus] other than 200 fails the feed.
ApiClient api({Map<String?, Map<String, Object?>> pages = const {}, int activityStatus = 200, List<String>? requests}) =>
  ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests?.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
    final path = request.url.path;
    if (request.method == 'GET' && path == '/v1/me/activity') {
      if (activityStatus != 200) return json({'statusCode': activityStatus, 'code': 'SERVICE_UNAVAILABLE', 'message': 'Unavailable'}, activityStatus);
      return json(pages[request.url.queryParameters['after']] ?? {'activity': [], 'nextCursor': null});
    }
    return switch ((request.method, path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
      ('GET', '/v1/me/communities') => json({'communities': [
        {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248, 'description': 'Weekend rides out of Dhaka.',
          'visibility': 'private'},
        {'id': city, 'name': 'City Cyclists', 'role': 'Member', 'memberCount': 3},
      ], 'nextCursor': null}),
      ('GET', '/v1/me/rides') => json({'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/rides') => json({'role': 'Member', 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/rides/history') => json({'role': 'Member', 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/rides/history/stats') => json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null}),
      ('GET', '/v1/communities/$mountain/members') => json({'members': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/announcements') => json({'announcements': [
        {'id': rain, 'title': 'Rain plan', 'body': 'If it rains we ride on Monday.', 'createdAt': '2026-12-19T05:00:00.000Z',
          'author': {'accountId': '22222222-2222-4222-8222-222222222222', 'displayName': 'Rahim', 'role': 'Leader'}},
      ], 'nextCursor': null}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

Future<void> openHome(WidgetTester tester, ApiClient client) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: const Scaffold(body: HomeScreen())))));
  await tester.pumpAndSettle();
}

Finder bell({required bool fresh}) => find.byTooltip(fresh ? 'Activity, new since you last looked' : 'Activity');

void main() {
  test('activity items read every kind, leave out kinds this app does not know and refuse inconsistent ones', () {
    final announced = ActivityItem.fromJson(announcementItem(rain, 'Rain plan', '2026-12-19T05:00:00.000Z', mine: true))!;
    expect((announced.kind, announced.text, announced.announcementId, announced.rideId, announced.mine),
      (ActivityKind.announcement, 'Announcement: Rain plan', rain, null, true));
    final started = ActivityItem.fromJson(rideItem('ride_started', hills, 'Sunday Hills Ride', '2026-12-19T04:00:00.000Z'))!;
    expect((started.kind, started.text, started.rideId, started.community.name), (ActivityKind.rideStarted, 'Ride started: Sunday Hills Ride', hills, 'Mountain Riders'));
    expect(ActivityItem.fromJson({...rideItem('ride_started', hills, null, '2026-12-19T04:00:00.000Z'), 'kind': 'ride_joined'}), isNull);
    expect(() => ActivityItem.fromJson({...announcementItem(rain, 'x', '2026-12-19T05:00:00.000Z'), 'kind': 'ride_created'}), throwsFormatException);
    expect(() => ActivityItem.fromJson({...rideItem('ride_created', hills, null, '2026-12-19T04:00:00.000Z'), 'kind': 'announcement'}),
      throwsFormatException);
  });

  test('Home shows each ride once, at its latest step, and every announcement', () {
    final items = [
      ActivityItem.fromJson(rideItem('ride_ended', hills, 'Sunday Hills Ride', '2026-12-19T09:00:00.000Z'))!,
      ActivityItem.fromJson(announcementItem(rain, 'Rain plan', '2026-12-19T08:00:00.000Z'))!,
      ActivityItem.fromJson(rideItem('ride_started', hills, 'Sunday Hills Ride', '2026-12-19T07:00:00.000Z'))!,
      ActivityItem.fromJson(rideItem('ride_created', ride(1), 'Riverside', '2026-12-19T06:00:00.000Z'))!,
      ActivityItem.fromJson(rideItem('ride_created', ride(2), 'Old one', '2026-12-19T05:00:00.000Z'))!,
    ];
    expect(homeActivity(items).map((item) => item.text), ['Ride completed: Sunday Hills Ride', 'Announcement: Rain plan', 'New ride planned: Riverside']);
  });

  test('the seen time only moves forward, and the rider\'s own activity is never new to them', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final seen = ActivitySeen(me);
    expect(await seen.read(), isNull);
    await seen.markSeen(DateTime.utc(2026, 12, 19, 6));
    await seen.markSeen(DateTime.utc(2026, 12, 19, 5));
    expect(await seen.read(), DateTime.utc(2026, 12, 19, 6));
    final mine = ActivityItem.fromJson(announcementItem(rain, 'Mine', '2026-12-19T07:00:00.000Z', mine: true))!;
    final theirs = ActivityItem.fromJson(rideItem('ride_created', hills, null, '2026-12-19T07:00:00.000Z'))!;
    final older = ActivityItem.fromJson(rideItem('ride_created', hills, null, '2026-12-19T05:30:00.000Z'))!;
    expect(hasNewActivity([mine], null), isFalse);
    expect(hasNewActivity([theirs], DateTime.utc(2026, 12, 19, 6)), isTrue);
    expect(hasNewActivity([older], DateTime.utc(2026, 12, 19, 6)), isFalse);
    // It is one of the account's rows, so it goes with them.
    await clearAccountData(me);
    expect(await seen.read(), isNull);
  });

  testWidgets('the bell shows new activity, opens the Activity list with more pages, and is quiet once seen', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final requests = <String>[];
    final first = [
      announcementItem(rain, 'Rain plan', '2026-12-19T05:00:00.000Z'),
      rideItem('ride_started', hills, 'Sunday Hills Ride', '2026-12-19T04:00:00.000Z'),
      for (var n = 1; n <= 18; n++) rideItem('ride_created', ride(n), 'Ride $n', '2026-12-18T${(23 - n).toString().padLeft(2, '0')}:00:00.000Z',
        community: city, name: 'City Cyclists'),
    ];
    await openHome(tester, api(requests: requests, pages: {
      null: {'activity': first, 'nextCursor': 'ride-created-${ride(18)}'},
      'ride-created-${ride(18)}': {'activity': [
        // A repeat from the first page is shown once.
        first.last,
        rideItem('ride_created', ride(19), 'Oldest ride', '2026-12-17T08:00:00.000Z', community: city, name: 'City Cyclists'),
      ], 'nextCursor': null},
    }));

    expect(find.text('Announcement: Rain plan'), findsOneWidget);
    expect(find.text('Ride started: Sunday Hills Ride'), findsOneWidget);
    expect(find.text('New ride planned: Ride 1'), findsOneWidget);
    expect(find.text('New ride planned: Ride 2'), findsNothing);
    expect(bell(fresh: true), findsOneWidget);

    await tester.tap(bell(fresh: true));
    await tester.pumpAndSettle();
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Announcement: Rain plan'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Show more activity'), 300);
    expect(find.text('New ride planned: Ride 18'), findsOneWidget);
    expect(find.text('New ride planned: Oldest ride'), findsNothing);
    await tester.tap(find.text('Show more activity'));
    await tester.pumpAndSettle();
    expect(find.text('New ride planned: Ride 18'), findsOneWidget);
    expect(find.text('New ride planned: Oldest ride'), findsOneWidget);
    expect(find.text('Show more activity'), findsNothing);
    expect(await const FlutterSecureStorage().read(key: seenKey), '2026-12-19T05:00:00.000Z');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(bell(fresh: false), findsOneWidget);
    expect(requests.where((r) => r.startsWith('GET /v1/communities/')), isEmpty);
  });

  testWidgets('the rider\'s own posts and activity already seen leave the bell quiet', (tester) async {
    FlutterSecureStorage.setMockInitialValues({seenKey: '2026-12-19T04:00:00.000Z'});
    await openHome(tester, api(pages: {
      null: {'activity': [
        announcementItem(rain, 'Rain plan', '2026-12-19T05:00:00.000Z', mine: true),
        rideItem('ride_started', hills, 'Sunday Hills Ride', '2026-12-19T04:00:00.000Z'),
      ], 'nextCursor': null},
    }));
    expect(bell(fresh: false), findsOneWidget);
    expect(find.text('Announcement: Rain plan'), findsOneWidget);
  });

  testWidgets('an announcement opens its community on the Announcements tab, with the community as its list gives it', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await openHome(tester, api(pages: {
      null: {'activity': [announcementItem(rain, 'Rain plan', '2026-12-19T05:00:00.000Z')], 'nextCursor': null},
    }));
    await tester.tap(find.text('Announcement: Rain plan'));
    await tester.pumpAndSettle();
    expect(find.text('Private community · 248 members'), findsOneWidget);
    expect(find.text('If it rains we ride on Monday.'), findsOneWidget);
  });

  testWidgets('Home says when activity could not load, keeps the rest, and says when there is none', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await openHome(tester, api(activityStatus: 503));
    expect(find.text('Activity unavailable'), findsOneWidget);
    expect(find.text('No rides planned yet'), findsOneWidget);
    expect(bell(fresh: false), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await openHome(tester, api());
    expect(find.text('No recent activity'), findsOneWidget);
    await tester.tap(bell(fresh: false));
    await tester.pumpAndSettle();
    expect(find.text('No activity yet'), findsOneWidget);
  });
}
