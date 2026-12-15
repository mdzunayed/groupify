import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/location_sharing.dart';
import 'package:groupify/main.dart';
import 'package:groupify/live/ride_chat.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/ride_chat_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const me = '33333333-3333-4333-8333-333333333333';
const rider = '44444444-4444-4444-8444-44444444abcd';
const base = '/v1/communities/$c/rides/$r';
final community = Community(id: c, name: 'Mountain Riders', role: CommunityRole.member);

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

class FakeSource implements PositionSource {
  final fixes = StreamController<Fix>.broadcast();

  @override
  Future<PermissionResult> requestPermission() async => PermissionResult.granted;

  @override
  Stream<Fix> watch() => fixes.stream;

  @override
  Future<Fix> current() async => Fix(latitude: 23.80, longitude: 90.40, accuracyM: 6, capturedAt: DateTime.now());
}

Map<String, Object?> rideJson() => {'role': 'Member', 'ride': {'id': r, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null,
  'title': 'Sunday Hills Ride', 'vehicleType': 'motorcycle', 'state': 'active', 'createdAt': '2026-12-15T08:00:00.000Z',
  'startedAt': '2026-12-15T09:00:00.000Z', 'endedAt': null, 'joined': true}};

Future<void> openLive(WidgetTester tester, ApiClient api, FakeSource source) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(), home: Builder(
    builder: (context) => Scaffold(body: Center(child: TextButton(child: const Text('Open'), onPressed: () =>
      Navigator.of(context).push(MaterialPageRoute<LiveRideExit>(
        builder: (_) => LiveRideScreen(community: community, rideId: r, positionSource: source))))))))));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('leaving the foreground stops sharing, withdraws consent and says so', (tester) async {
    final calls = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path} ${request.body}');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c, 'consented': (jsonDecode(request.body) as Map)['consented']}),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await openLive(tester, api, FakeSource());
    expect(find.text('No route was set for this ride.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Share'));
    await tester.pumpAndSettle();
    expect(calls.last, 'PUT $base/location-consent {"consented":true}');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(calls.last, 'PUT $base/location-consent {"consented":false}');

    // Frames stop while the app is hidden; the rider sees what happened when they come back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Location sharing stopped when Groupify left the screen.'), findsOneWidget);
    expect(find.text('Share your location'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('ride chat shows messages, keeps an unclear message for a retry and offers read acknowledgements', (tester) async {
    var sends = 0;
    final posts = <Object?>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      if (request.method == 'GET') {
        return json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': [
          {'id': 'a1111111-1111-4111-8111-111111111111', 'sequence': '1', 'senderAccountId': rider, 'kind': 'announcement',
           'viewerRelation': 'recipient', 'body': 'Fuel stop in 10 minutes', 'createdAt': '2026-12-15T09:10:00.000Z'},
        ]});
      }
      posts.add(jsonDecode(request.body));
      if (request.url.path.endsWith('/receipts')) return json({'updated': 1});
      sends++;
      if (sends == 1) throw http.ClientException('offline');
      return json({'message': {'id': 'b1111111-1111-4111-8111-111111111111', 'sequence': '2', 'senderAccountId': me, 'kind': 'text',
        'viewerRelation': 'sender', 'body': (jsonDecode(request.body) as Map)['text'], 'createdAt': '2026-12-15T09:11:00.000Z'}});
    }));
    final room = RideChat(api: api, communityId: c, rideId: r);
    await tester.binding.setSurfaceSize(const Size(430, 932));
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: RideChatScreen(chat: room, rideTitle: 'Sunday Hills Ride',
      canAnnounce: false)));
    await tester.pumpAndSettle();

    expect(find.text('Fuel stop in 10 minutes'), findsOneWidget);
    expect(find.textContaining('Announcement · Rider ·abcd'), findsOneWidget);
    expect(posts.single, {'messageIds': ['a1111111-1111-4111-8111-111111111111'], 'status': 'delivered'});

    await tester.enterText(find.byType(TextField), 'On my way');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not confirmed.'), findsOneWidget);
    final key = (posts.last as Map)['requestKey'];
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(posts.last, {'requestKey': key, 'text': 'On my way'});
    expect(find.text('On my way'), findsOneWidget);
    expect(find.textContaining('Not confirmed.'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Mark displayed messages as read'));
    await tester.pumpAndSettle();
    expect(posts.last, {'messageIds': ['a1111111-1111-4111-8111-111111111111'], 'status': 'read'});
    expect(find.text('Mark displayed messages as read'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(room.messages, isEmpty);
    room.dispose();
  });

  testWidgets('the live ride shares location on request, shows riders when asked, and leaves the ride', (tester) async {
    final calls = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      final path = request.url.path;
      calls.add('${request.method} $path${request.body.isEmpty ? '' : ' ${request.body}'}');
      return switch ((request.method, path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json({'role': 'Member', 'ride': {'id': r, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null,
          'title': 'Sunday Hills Ride', 'vehicleType': 'motorcycle', 'state': 'active', 'createdAt': '2026-12-15T08:00:00.000Z',
          'startedAt': '2026-12-15T09:00:00.000Z', 'endedAt': null, 'joined': true}}),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 1, 'destination': {'latitude': 24.0, 'longitude': 90.4},
          'breakpoints': [{'latitude': 23.85, 'longitude': 90.4}]}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c,
          'consented': (jsonDecode(request.body) as Map)['consented']}),
        ('POST', '$base/location-samples') => json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'],
          'receivedAt': DateTime.now().toUtc().toIso8601String()}),
        ('GET', '$base/locations') => json({'rideId': r, 'communityId': c, 'nextCursor': null, 'locations': [
          for (final id in [me, rider]) {'accountId': id, 'latitude': 23.81, 'longitude': 90.41, 'accuracyM': 9,
            'capturedAt': DateTime.now().toUtc().toIso8601String(), 'receivedAt': DateTime.now().toUtc().toIso8601String()},
        ]}),
        ('POST', '$base/leave') => json({}),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final source = FakeSource();
    LiveRideExit? exit;
    await tester.binding.setSurfaceSize(const Size(430, 932));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(), home: Builder(
      builder: (context) => Scaffold(body: Center(child: TextButton(child: const Text('Open'), onPressed: () async {
        exit = await Navigator.of(context).push(MaterialPageRoute<LiveRideExit>(
          builder: (_) => LiveRideScreen(community: community, rideId: r, positionSource: source)));
      })))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Active Ride'), findsOneWidget);
    expect(find.text('Sunday Hills Ride'), findsOneWidget);
    expect(find.text('In Progress'), findsOneWidget);
    expect(find.text('Share your location'), findsOneWidget);
    // Nothing about this rider's location is sent or read before they ask.
    expect(calls.where((call) => call.contains('location')), isEmpty);

    await tester.tap(find.widgetWithText(TextButton, 'Share'));
    await tester.pumpAndSettle();
    expect(calls.last, 'PUT $base/location-consent {"consented":true}');
    expect(find.text('Sharing on · waiting for your first location'), findsOneWidget);

    source.fixes.add(Fix(latitude: 23.80, longitude: 90.40, accuracyM: 6, capturedAt: DateTime.now().add(const Duration(seconds: 3))));
    await tester.pumpAndSettle();
    expect(calls.last, startsWith('POST $base/location-samples'));
    expect(find.text('5.6 km to Breakpoint 1'), findsOneWidget);
    expect(find.textContaining('Straight line · your point reached the server'), findsOneWidget);
    expect(find.text('22 km'), findsOneWidget);

    await tester.tap(find.text('Participants'));
    await tester.pumpAndSettle();
    expect(find.text('Rider ·abcd'), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(calls.last, 'GET $base/locations');
    expect(find.text('Rider ·abcd'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.textContaining('1 sharing location'), findsNothing);
    expect(find.textContaining('2 sharing location'), findsOneWidget);

    await tester.tap(find.text('Ride Info'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(OutlinedButton, 'Leave ride'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Leave ride'));
    await tester.pumpAndSettle();
    expect(find.text('Leave this ride?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Leave ride'));
    await tester.pumpAndSettle();

    // Sharing stops and consent is withdrawn before the ride command.
    final withdraw = calls.indexOf('PUT $base/location-consent {"consented":false}');
    expect(withdraw, greaterThan(0));
    expect(calls.indexOf('POST $base/leave {}'), greaterThan(withdraw));
    expect(exit, LiveRideExit.left);
    expect(find.text('Active Ride'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
