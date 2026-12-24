import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/polyline.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/chat_queue.dart';
import 'package:groupify/live/location_sharing.dart';
import 'package:groupify/main.dart';
import 'package:groupify/live/ride_chat.dart';
import 'package:groupify/live/sos.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/ride_chat_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/map_imagery.dart';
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
  FakeSource({this.background = false});
  final fixes = StreamController<Fix>.broadcast();

  /// Like Android, where sharing carries on in the background (ADR-080).
  @override
  final bool background;

  @override
  Future<PermissionResult> requestPermission() async => PermissionResult.granted;

  @override
  Stream<Fix> watch({bool saving = false}) => fixes.stream;

  @override
  Future<Fix> current() async => Fix(latitude: 23.80, longitude: 90.40, accuracyM: 6, capturedAt: DateTime.now());
}

Map<String, Object?> rideJson() => {'role': 'Member', 'ride': {'id': r, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null,
  'title': 'Sunday Hills Ride', 'vehicleType': 'motorcycle', 'state': 'active', 'createdAt': '2026-12-15T08:00:00.000Z',
  'startedAt': '2026-12-15T09:00:00.000Z', 'endedAt': null, 'joined': true}};

/// No SOS is active on the ride.
http.Response noSos() => json({'rideId': r, 'emergencies': [], 'nextCursor': null});

Future<void> openLive(WidgetTester tester, ApiClient api, FakeSource source, {Community? at, SosStore? store,
    ChatQueue? chatQueue}) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(),
    // The SOS pulse honours "reduce motion"; with it on, frames settle.
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
    home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(child: const Text('Open'), onPressed: () =>
      Navigator.of(context).push(MaterialPageRoute<LiveRideExit>(builder: (_) => LiveRideScreen(community: at ?? community,
        rideId: r, positionSource: source, sosStore: store ?? MemorySosStore(), chatQueue: chatQueue))))))))));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('on Android sharing carries on in the background, and the rider is told when they come back', (tester) async {
    final calls = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path} ${request.body}');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c, 'consented': (jsonDecode(request.body) as Map)['consented']}),
        ('POST', '$base/location-samples') => json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'], 'receivedAt': DateTime.now().toUtc().toIso8601String()}),
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final source = FakeSource(background: true);
    await openLive(tester, api, source);
    await tester.tap(find.widgetWithText(TextButton, 'Share'));
    await tester.pumpAndSettle();
    expect(calls.last, 'PUT $base/location-consent {"consented":true}');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(calls.where((call) => call.contains('"consented":false')), isEmpty);
    // A reading in the background is still sent.
    source.fixes.add(Fix(latitude: 23.81, longitude: 90.41, accuracyM: 6, capturedAt: DateTime.now().add(const Duration(seconds: 3))));
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls.where((call) => call.startsWith('POST $base/location-samples')), hasLength(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Your location kept being shared while Groupify was in the background.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Stop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('leaving the foreground stops sharing, withdraws consent and says so', (tester) async {
    final calls = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path} ${request.body}');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c, 'consented': (jsonDecode(request.body) as Map)['consented']}),
        ('GET', '$base/emergencies/active') => noSos(),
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
    // The sharing card says what was cleared, in amber, with Share (design page 29).
    expect(find.text('Location sharing stopped when Groupify left the screen.'), findsOneWidget);
    expect(find.text('Sharing stopped'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Share'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('when Groupify cannot be reached, sharing pauses, says what waits and tries again on request', (tester) async {
    var offline = true;
    final calls = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path} ${request.body}');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c, 'consented': (jsonDecode(request.body) as Map)['consented']}),
        ('POST', '$base/location-samples') when offline => throw http.ClientException('offline'),
        ('POST', '$base/location-samples') => json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'],
          'receivedAt': DateTime.now().toUtc().toIso8601String()}),
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final source = FakeSource();
    await openLive(tester, api, source);
    await tester.tap(find.widgetWithText(TextButton, 'Share'));
    await tester.pumpAndSettle();
    source.fixes.add(Fix(latitude: 23.80, longitude: 90.40, accuracyM: 6, capturedAt: DateTime.now().add(const Duration(seconds: 3))));
    await tester.pumpAndSettle();
    expect(find.text('Location not sent yet'), findsOneWidget);
    expect(find.textContaining('1 location is waiting on this page.'), findsOneWidget);
    expect(find.textContaining('tries again every 15 s, for up to 5 minutes'), findsOneWidget);
    expect(source.fixes.hasListener, isFalse);

    offline = false;
    await tester.tap(find.widgetWithText(TextButton, 'Try now'));
    await tester.pumpAndSettle();
    expect(find.text('Location not sent yet'), findsNothing);
    expect(find.textContaining('your point reached the server'), findsOneWidget);
    expect(source.fixes.hasListener, isTrue);
    final sent = calls.where((call) => call.startsWith('POST $base/location-samples')).toList();
    expect(sent, hasLength(2));
    expect(sent.toSet(), hasLength(1));

    await tester.tap(find.widgetWithText(TextButton, 'Stop'));
    await tester.pumpAndSettle();
    expect(calls.last, 'PUT $base/location-consent {"consented":false}');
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
    expect(find.textContaining('Announcement from Rider ·abcd'), findsOneWidget);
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

  testWidgets('unsent chat messages show on the chat entry, wait in order and go out once the connection is back', (tester) async {
    const first = 'c1111111-1111-4111-8111-111111111111';
    const second = 'c2222222-2222-4222-8222-222222222222';
    final queue = MemoryChatQueue();
    await queue.write('local.$c.$r', [
      ChatDraft(requestKey: first, text: 'Left the city', announcement: false, createdAt: DateTime.utc(2026, 12, 15, 9, 50)),
      ChatDraft(requestKey: second, text: 'Tea break at Savar', announcement: false, createdAt: DateTime.utc(2026, 12, 15, 9, 51)),
    ]);
    var offline = true;
    final sent = <Object?>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('GET', '$base/emergencies/active') => noSos(),
        ('GET', '$base/messages') => json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []}),
        ('POST', '$base/messages') when offline => throw http.ClientException('offline'),
        ('POST', '$base/messages') => () {
          final body = jsonDecode(request.body) as Map;
          sent.add(body['requestKey']);
          return json({'message': {'id': body['requestKey'], 'sequence': '${sent.length}', 'senderAccountId': me, 'kind': 'text',
            'viewerRelation': 'sender', 'body': body['text'], 'createdAt': '2026-12-15T09:5${sent.length}:30.000Z'}});
        }(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await openLive(tester, api, FakeSource(), chatQueue: queue);
    await tester.tap(find.text('Ride Info'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open ride chat · 2 unsent'));
    await tester.tap(find.text('Open ride chat · 2 unsent'));
    await tester.pumpAndSettle();

    expect(find.text('Left the city'), findsOneWidget);
    expect(find.textContaining('Not confirmed.'), findsOneWidget);
    expect(find.textContaining('Trying again automatically.'), findsOneWidget);
    expect(find.text('Waiting for the message above.'), findsOneWidget);
    expect(sent, isEmpty);

    offline = false;
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(sent, [first, second]);
    expect(find.textContaining('Not confirmed.'), findsNothing);
    expect(find.text('Waiting for the message above.'), findsNothing);
    expect(find.text('Tea break at Savar'), findsOneWidget);
    expect(await queue.read('local.$c.$r'), isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Open ride chat'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('leaving the ride says unsent chat messages are deleted, and deletes them', (tester) async {
    final queue = MemoryChatQueue();
    await queue.write('local.$c.$r', [
      ChatDraft(requestKey: 'c1111111-1111-4111-8111-111111111111', text: 'Left the city', announcement: false,
        createdAt: DateTime.utc(2026, 12, 15, 9, 50)),
    ]);
    final calls = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('GET', '$base/emergencies/active') => noSos(),
        ('POST', '$base/leave') => json({}),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await openLive(tester, api, FakeSource(), chatQueue: queue);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Ride chat · 1 unsent'), findsOneWidget);
    await tester.tap(find.text('Leave ride').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Your 1 unsent chat message is deleted.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Leave ride'));
    await tester.pumpAndSettle();
    expect(calls, contains('POST $base/leave'));
    expect(await queue.read('local.$c.$r'), isEmpty);
    // Nothing was sent: chat was never opened.
    expect(calls.where((call) => call.contains('/messages')), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('with map imagery, the credits sit above the riders button and open clear of the talk button', (tester) async {
    debugMapImagery = MapImagery.fromKey('0123456789abcdef0123456789abcdef');
    addTearDown(() => debugMapImagery = null);
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 1, 'destination': {'latitude': 23.88, 'longitude': 90.38},
          'breakpoints': [{'latitude': 23.75, 'longitude': 90.38}]}),
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await openLive(tester, api, FakeSource());

    final riders = tester.getRect(find.bySemanticsLabel('Show rider positions'));
    final talk = tester.getRect(find.bySemanticsLabel(RegExp('^Push to talk')));
    final button = tester.getRect(find.byTooltip('Hide map credits'));
    final credits = tester.getRect(find.ancestor(of: find.textContaining('Powered by', findRichText: true),
      matching: find.byType(Container)).first);
    expect(button.center.dx, riders.center.dx);
    expect(button.bottom, lessThanOrEqualTo(riders.top));
    expect(credits.bottom, lessThanOrEqualTo(button.top));
    expect(credits.overlaps(talk), isFalse);
    expect(credits.overlaps(riders), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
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
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final source = FakeSource();
    LiveRideExit? exit;
    await tester.binding.setSurfaceSize(const Size(430, 932));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(), home: Builder(
      builder: (context) => Scaffold(body: Center(child: TextButton(child: const Text('Open'), onPressed: () async {
        exit = await Navigator.of(context).push(MaterialPageRoute<LiveRideExit>(
          builder: (_) => LiveRideScreen(community: community, rideId: r, positionSource: source, sosStore: MemorySosStore())));
      })))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // The top bar names the ride (design page 28).
    expect(find.text('Sunday Hills Ride'), findsOneWidget);
    expect(tester.getSemantics(find.text('Sunday Hills Ride')), isSemantics(isHeader: true));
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
    expect(find.text('5.6 km to Breakpoint\u00A01'), findsOneWidget);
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
    expect(find.text('In Progress'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('named stops show where the ride goes and name the next stop', (tester) async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 1,
          'destination': {'latitude': 24.0, 'longitude': 90.4, 'name': 'Lakeview Point'},
          'breakpoints': [{'latitude': 23.85, 'longitude': 90.4, 'name': 'Riverside Cafe'}]}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c,
          'consented': (jsonDecode(request.body) as Map)['consented']}),
        ('POST', '$base/location-samples') => json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'],
          'receivedAt': DateTime.now().toUtc().toIso8601String()}),
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final source = FakeSource();
    await openLive(tester, api, source);
    // As in the design: "To Lakeview Point" under the ride title.
    expect(find.text('To Lakeview Point'), findsOneWidget);
    expect(find.text('Mountain Riders'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Share'));
    await tester.pumpAndSettle();
    source.fixes.add(Fix(latitude: 23.80, longitude: 90.40, accuracyM: 6, capturedAt: DateTime.now().add(const Duration(seconds: 3))));
    await tester.pumpAndSettle();
    expect(find.text('5.6 km to Riverside Cafe'), findsOneWidget);

    await tester.tap(find.text('Ride Info'));
    await tester.pumpAndSettle();
    expect(find.text('Lakeview Point'), findsOneWidget);
    await tester.tap(find.text('Navigation'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('About these numbers'));
    await tester.tap(find.bySemanticsLabel('About these numbers'));
    await tester.pumpAndSettle();
    expect(find.text('Next stop: Riverside Cafe, 5.6 km away in a straight line'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('the live ride says how many riders are on it, as in the design', (tester) async {
    final body = rideJson();
    (body['ride'] as Map<String, Object?>)['participantCount'] = 18;
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(body),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await openLive(tester, api, FakeSource());
    expect(find.text('Live · 18 riders'), findsOneWidget);
    expect(find.text('Participants (18)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('with a road, the next stop and Remaining are measured along it, and in straight lines off it', (tester) async {
    const start = RidePoint(23.80, 90.40), bend = RidePoint(23.825, 90.41), cafe = RidePoint(23.85, 90.40);
    const middle = RidePoint(23.925, 90.40), lake = RidePoint(24.0, 90.4);
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
        ('GET', base) => json(rideJson()),
        // The road bends east through "bend" on its 6 km to the cafe, then runs 17 km north to the lake.
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 1,
          'destination': {'latitude': 24.0, 'longitude': 90.4, 'name': 'Lakeview Point'},
          'breakpoints': [{'latitude': 23.80, 'longitude': 90.40}, {'latitude': 23.85, 'longitude': 90.4, 'name': 'Riverside Cafe'}],
          'road': {'mode': 'motorcycle', 'legs': [
            {'distanceMeters': 6000, 'points': encodePolyline(const [start, bend, cafe])},
            {'distanceMeters': 17000, 'points': encodePolyline(const [cafe, middle, lake])},
          ]}}),
        ('PUT', '$base/location-consent') => json({'rideId': r, 'communityId': c,
          'consented': (jsonDecode(request.body) as Map)['consented']}),
        ('POST', '$base/location-samples') => json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'],
          'receivedAt': DateTime.now().toUtc().toIso8601String()}),
        ('GET', '$base/emergencies/active') => noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final source = FakeSource();
    await openLive(tester, api, source);
    expect(find.text('To destination'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Share'));
    await tester.pumpAndSettle();
    source.fixes.add(Fix(latitude: bend.latitude, longitude: bend.longitude, accuracyM: 6,
      capturedAt: DateTime.now().add(const Duration(seconds: 3))));
    await tester.pumpAndSettle();
    // Halfway along the 6 km to the cafe, and 3 + 17 km to the end of the route.
    expect(find.text('3.0 km to Riverside Cafe'), findsOneWidget);
    expect(find.textContaining('Along the road · your point reached the server'), findsOneWidget);
    expect(find.text('20 km'), findsOneWidget);
    expect(find.text('Remaining'), findsOneWidget);
    expect(find.text('To destination'), findsNothing);
    expect(find.text('Distances along the planned road · no ETA'), findsOneWidget);

    await tester.ensureVisible(find.bySemanticsLabel('About these numbers'));
    await tester.tap(find.bySemanticsLabel('About these numbers'));
    await tester.pumpAndSettle();
    expect(find.text('Next stop: Riverside Cafe, 3.0 km away along the road'), findsOneWidget);
    expect(find.textContaining('More than 250 m from that road'), findsOneWidget);
    expect(find.text('ETA and turn-by-turn directions are not part of rides yet. The road on the map is the route the '
      'leader planned.'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    // A kilometre west of the road, on the straight line between the first two stops, distances are straight lines.
    source.fixes.add(Fix(latitude: 23.825, longitude: 90.40, accuracyM: 6,
      capturedAt: DateTime.now().add(const Duration(seconds: 15))));
    await tester.pumpAndSettle();
    expect(find.text('2.8 km to Riverside Cafe'), findsOneWidget);
    expect(find.textContaining('Straight line · your point reached the server'), findsOneWidget);
    expect(find.text('To destination'), findsOneWidget);
    expect(find.text('Remaining'), findsNothing);
    expect(find.text('Straight-line distances · no ETA'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('SOS asks first, then shows only confirmed status, and stays active after Close', (tester) async {
    const sosId = '66666666-6666-4666-8666-666666666666';
    final calls = <String>[];
    var recorded = false;
    Map<String, Object?> sos({String? relation}) => {'id': sosId, 'rideId': r, 'triggeredBy': me,
      'triggeredAt': DateTime.now().toUtc().toIso8601String(), 'state': 'active', 'resolvedBy': null, 'resolvedAt': null,
      if (relation != null) ...{'viewerRelation': relation, 'location': null}};
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path}${request.body.isEmpty ? '' : ' ${request.body}'}');
      switch ((request.method, request.url.path)) {
        case ('POST', '/v1/accounts/bootstrap'): return json({'accountId': me});
        case ('GET', base): return json(rideJson());
        case ('GET', '$base/route'): return json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []});
        case ('GET', '$base/emergencies/active'):
          return json({'rideId': r, 'emergencies': [if (recorded) sos(relation: 'trigger')], 'nextCursor': null});
        case ('POST', '$base/emergencies'):
          recorded = true;
          return json({'emergency': sos(), 'deliveryStatus': 'unconfirmed'});
        case ('GET', '$base/emergencies/$sosId/receipts'):
          return json({'emergencyId': sosId, 'intendedRecipients': 3, 'foregroundAcknowledgedRecipients': 1});
      }
      return json({'statusCode': 404}, 404);
    }));
    final store = MemorySosStore();
    await openLive(tester, api, FakeSource(), store: store);

    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.text('Send SOS to your ride?'), findsOneWidget);
    expect(find.text('This is not a call to emergency services. Call your local emergency number if you need them.'), findsOneWidget);
    expect(find.textContaining('You are not sharing your location'), findsOneWidget);
    expect(calls.where((call) => call.startsWith('POST $base/emergencies')), isEmpty, reason: 'nothing is sent before confirming');

    await tester.tap(find.widgetWithText(FilledButton, 'Send SOS'));
    await tester.pumpAndSettle();
    final send = calls.singleWhere((call) => call.startsWith('POST $base/emergencies '));
    expect(send, matches(RegExp(r'\{"requestKey":"[0-9a-f-]{36}"\}$')));
    expect(await store.read('$me.$c.$r'), isNull, reason: 'the saved SOS is cleared once the server records it');

    expect(find.text('SOS is active'), findsOneWidget);
    expect(find.text('Recorded by the server'), findsOneWidget);
    expect(find.text("Shown on 1 of 3 riders' apps"), findsOneWidget);
    expect(find.text('Location unavailable'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Share my location'), findsOneWidget);
    expect(find.textContaining('Your SOS stays active until a ride Leader or Co-leader resolves it.'), findsOneWidget);
    expect(find.textContaining('call your local emergency number'), findsOneWidget);
    expect(find.textContaining('has been shared'), findsNothing);
    expect(find.textContaining('leader alerted'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('In Progress'), findsOneWidget);
    expect(find.text('Your SOS is active'), findsOneWidget);

    // The SOS button now opens the active SOS instead of sending another.
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.text('Send SOS to your ride?'), findsNothing);
    expect(find.text('SOS is active'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.startsWith('POST $base/emergencies ')), hasLength(1));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets("another rider's SOS shows as a banner and a map marker, is acknowledged, and a Leader can resolve it", (tester) async {
    const sosId = '77777777-7777-4777-8777-777777777777';
    final calls = <String>[];
    var resolved = false;
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path}${request.body.isEmpty ? '' : ' ${request.body}'}');
      switch ((request.method, request.url.path)) {
        case ('POST', '/v1/accounts/bootstrap'): return json({'accountId': me});
        case ('GET', base): return json({...rideJson(), 'role': 'Leader'});
        case ('GET', '$base/route'): return json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []});
        case ('GET', '$base/emergencies/active'):
          return json({'rideId': r, 'nextCursor': null, 'emergencies': [
            if (!resolved) {'id': sosId, 'rideId': r, 'triggeredBy': rider, 'triggeredAt': DateTime.now().toUtc().toIso8601String(),
              'state': 'active', 'resolvedBy': null, 'resolvedAt': null, 'viewerRelation': 'recipient',
              'location': {'latitude': 23.81, 'longitude': 90.41, 'accuracyM': 12, 'capturedAt': DateTime.now().toUtc().toIso8601String()}},
          ]});
        case ('POST', '$base/emergencies/receipts'): return json({'emergencyIds': [sosId]});
        case ('POST', '$base/emergencies/$sosId/resolve'):
          resolved = true;
          return json({'id': sosId, 'rideId': r, 'triggeredBy': rider, 'triggeredAt': '2026-12-15T10:00:00.000Z', 'state': 'resolved',
            'resolvedBy': me, 'resolvedAt': DateTime.now().toUtc().toIso8601String()});
      }
      return json({'statusCode': 404}, 404);
    }));
    await openLive(tester, api, FakeSource(), at: Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader));

    expect(find.text('Rider ·abcd needs help'), findsOneWidget);
    expect(find.textContaining('last known point ±12'), findsOneWidget);
    expect(calls, contains('POST $base/emergencies/receipts {"emergencyIds":["$sosId"]}'));
    expect(find.text('SOS'), findsOneWidget, reason: 'the SOS button');
    expect(find.text('SOS · Rider ·abcd', skipOffstage: false), findsOneWidget, reason: 'the map marker says whose SOS it is');

    await tester.tap(find.text('Rider ·abcd needs help'));
    await tester.pumpAndSettle();
    // Design page 53: the list is "SOS on this ride", with the not-an-emergency line.
    expect(find.text('SOS on this ride'), findsOneWidget);
    expect(find.text('Not a call to emergency services. Call your local emergency number if someone needs urgent help.'),
      findsWidgets);
    expect(find.widgetWithText(TextButton, 'Show on map'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Resolve'));
    await tester.pumpAndSettle();
    expect(find.text('Resolve this SOS?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Resolve').last);
    await tester.pumpAndSettle();
    expect(calls, contains('POST $base/emergencies/$sosId/resolve {}'));
    expect(find.text('No SOS is active on this ride.'), findsOneWidget);

    await tester.tapAt(const Offset(200, 60));
    await tester.pumpAndSettle();
    expect(find.text('Rider ·abcd needs help'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets('the PTT button opens floor control, which says voice is not connected and gives the floor back on close', (tester) async {
    final calls = <String>[];
    Map<String, Object?>? speaker;
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls.add('${request.method} ${request.url.path} ${request.body}');
      switch ((request.method, request.url.path)) {
        case ('POST', '/v1/accounts/bootstrap'): return json({'accountId': me});
        case ('GET', base): return json(rideJson());
        case ('GET', '$base/route'): return json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []});
        case ('GET', '$base/emergencies/active'): return noSos();
        case ('GET', '$base/speaker'): return json({'rideId': r, 'speaker': speaker});
        case ('POST', '$base/speaker/claim'):
          speaker = {'accountId': me, 'role': 'Member', 'claimedAt': '2026-12-15T09:30:00.000Z',
            'control': {'sessionId': (jsonDecode(request.body) as Map)['sessionId'], 'fence': '1'}};
          return json({'rideId': r, 'speaker': speaker});
        case ('POST', '$base/speaker/release'):
          speaker = null;
          return json({'released': true});
      }
      return json({'statusCode': 404}, 404);
    }));
    await openLive(tester, api, FakeSource());
    await tester.tap(find.bySemanticsLabel('Push to talk, floor control only'));
    await tester.pumpAndSettle();
    expect(find.text('Group channel'), findsOneWidget);
    expect(find.text('Voice not connected'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Tap to talk'));
    await tester.pumpAndSettle();
    expect(find.text('You have the floor'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.startsWith('POST $base/speaker/release')), hasLength(1));
    expect(speaker, isNull);
    expect(find.text('Group channel'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
