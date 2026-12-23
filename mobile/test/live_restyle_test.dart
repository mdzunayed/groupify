import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/chat_queue.dart';
import 'package:groupify/live/ride_chat.dart';
import 'package:groupify/live/sos.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/ride_chat_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/member_avatar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'live_ride_test.dart';

const sosId = '77777777-7777-4777-8777-777777777777';

/// A live ride; [state] "completed" closes it on this screen. [sos] adds another rider's SOS with a location.
ApiClient api({String state = 'active', String role = 'Member', bool sos = false, List<String>? sent,
    List<Map<String, Object?>> locations = const []}) =>
  ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    sent?.add('${request.method} ${request.url.path}');
    return switch ((request.method, request.url.path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
      ('GET', base) => json({...rideJson(), 'role': role, 'ride': {...(rideJson()['ride'] as Map), 'state': state}}),
      ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 0, 'destination': null, 'breakpoints': []}),
      ('GET', '$base/participants') => json({'others': 0, 'participants': [
        {'accountId': rider, 'displayName': 'Sana Karim', 'role': 'Co-leader'},
      ]}),
      ('GET', '$base/locations') => json({'rideId': r, 'communityId': c, 'nextCursor': null, 'locations': locations}),
      ('GET', '$base/emergencies/active') => json({'rideId': r, 'nextCursor': null, 'emergencies': [
        if (sos) {'id': sosId, 'rideId': r, 'triggeredBy': rider, 'triggeredAt': DateTime.now().toUtc().toIso8601String(),
          'state': 'active', 'resolvedBy': null, 'resolvedAt': null, 'viewerRelation': 'recipient',
          'location': {'latitude': 23.81, 'longitude': 90.41, 'accuracyM': 12, 'capturedAt': DateTime.now().toUtc().toIso8601String()}},
      ]}),
      ('POST', '$base/emergencies/receipts') => json({'emergencyIds': [sosId]}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

/// Opens the live ride on a phone of [size] with text at [scale].
Future<void> openAt(WidgetTester tester, ApiClient client, {Size size = const Size(430, 932), double scale = 1,
    Community? at}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true,
      textScaler: TextScaler.linear(scale)), child: child!),
    home: LiveRideScreen(community: at ?? community, rideId: r, positionSource: FakeSource(), sosStore: MemorySosStore()))));
  await tester.pumpAndSettle();
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
}

Map<String, Object?> point(String id, Duration age) {
  final at = DateTime.now().subtract(age).toUtc().toIso8601String();
  return {'accountId': id, 'latitude': 23.81, 'longitude': 90.41, 'accuracyM': 9, 'capturedAt': at, 'receivedAt': at};
}

void main() {
  testWidgets('when push-to-talk cannot open it looks off, and a tap still says why (4.5)', (tester) async {
    await openAt(tester, api(state: 'completed'));
    expect(find.text('PTT off'), findsOneWidget);
    expect(find.text('PTT'), findsNothing);
    expect(find.bySemanticsLabel('Push to talk, off. Tap to hear why'), findsOneWidget);
    await tester.tap(find.text('PTT off'));
    await tester.pump();
    expect(find.text('This ride is no longer open here, so push-to-talk is closed.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('an open ride shows the PTT button as on', (tester) async {
    await openAt(tester, api());
    expect(find.text('PTT'), findsOneWidget);
    expect(find.text('PTT off'), findsNothing);
    await close(tester);
  });

  testWidgets('with no room over the map, SOS moves to the top bar and still asks first (4.8)', (tester) async {
    final sent = <String>[];
    await openAt(tester, api(sent: sent), size: const Size(320, 568), scale: 1.6);
    final sos = find.bySemanticsLabel('Send SOS');
    expect(sos, findsOneWidget, reason: 'one SOS control: the top bar replaces the button over the map');
    expect(tester.getRect(sos).top, lessThan(tester.getRect(find.text('Share your location')).top),
      reason: 'it sits in the top bar, above the sharing card');
    expect(tester.takeException(), isNull);

    await tester.tap(sos);
    await tester.pumpAndSettle();
    expect(find.text('Send SOS to your ride?'), findsOneWidget);
    expect(find.textContaining('not a call to emergency services'), findsOneWidget);
    expect(sent.where((call) => call.startsWith('POST $base/emergencies')), isEmpty, reason: 'nothing is sent before confirming');
    // On a small phone with large text the sheet scrolls to its buttons.
    await tester.ensureVisible(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Send SOS to your ride?'), findsNothing);
    expect(sent.where((call) => call.startsWith('POST $base/emergencies')), isEmpty);
    await close(tester);
  });

  testWidgets('with room, SOS stays over the map under the thumb', (tester) async {
    await openAt(tester, api());
    final sos = find.bySemanticsLabel('Send SOS');
    expect(sos, findsOneWidget);
    expect(tester.getRect(sos).top, greaterThan(tester.getRect(find.text('Share your location')).bottom));
    await close(tester);
  });

  testWidgets('the Resolve confirm uses the soft-red danger style, and the banner can open it (4.7)', (tester) async {
    await openAt(tester, api(role: 'Leader', sos: true), at: Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader));
    expect(find.text('Sana Karim needs help'), findsOneWidget);
    expect(find.textContaining('Not a call to emergency services'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Resolve'));
    await tester.pumpAndSettle();
    expect(find.text('Resolve this SOS?'), findsOneWidget);
    final resolve = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Resolve'));
    expect(resolve.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground);
    expect(resolve.style?.foregroundColor?.resolve({}), GColors.light.dangerText);
    await tester.tap(find.widgetWithText(TextButton, 'Keep active'));
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('Leave and End confirms use the danger style', (tester) async {
    await openAt(tester, api(role: 'Leader'), at: Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader));
    await tester.tap(find.text('Ride Info'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'End ride'));
    final end = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'End ride'));
    expect(end.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground);
    await tester.tap(find.widgetWithText(FilledButton, 'End ride'));
    await tester.pumpAndSettle();
    final confirm = tester.widget<TextButton>(find.widgetWithText(TextButton, 'End ride'));
    expect(confirm.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground);
    await tester.tap(find.widgetWithText(TextButton, 'Keep riding'));
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('rider markers and rows say Live or Last seen in words, with initials', (tester) async {
    const jonas = '99999999-9999-4999-8999-999999999999';
    await openAt(tester, api(locations: [point(rider, Duration.zero), point(jonas, const Duration(minutes: 6))]));
    await tester.tap(find.text('Participants'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    // On the map and in the list: the fresh point says "Live", the old one "Last seen".
    expect(find.text('Live', skipOffstage: false), findsNWidgets(2));
    expect(find.text('Last seen 6\u00A0min ago', skipOffstage: false), findsNWidgets(2));
    expect(find.text('SK', skipOffstage: false), findsNWidgets(2), reason: 'initials on the map marker and in the row');
    expect(find.text('Co-leader · just now · ±9\u00A0m'), findsOneWidget);
    await close(tester);
  });

  testWidgets('another rider\'s SOS marker is named, distinct from rider markers', (tester) async {
    await openAt(tester, api(sos: true));
    expect(find.text('SOS · Sana Karim', skipOffstage: false), findsOneWidget);
    // Rider positions stay off until turned on: no rider marker, only the SOS.
    expect(find.textContaining('Last seen', skipOffstage: false), findsNothing);
    expect(find.text('SK', skipOffstage: false), findsNothing);
    await close(tester);
  });

  group('ride chat', () {
    Future<RideChat> openChat(WidgetTester tester, {List<ChatDraft> drafts = const [], bool announcement = false}) async {
      final queue = MemoryChatQueue();
      await queue.write('acct.$c.$r', drafts);
      final client = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
        if (request.method == 'GET' && request.url.path == '$base/messages') {
          return json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': [
            if (announcement) {'id': 'a1111111-1111-4111-8111-111111111111', 'sequence': '1', 'senderAccountId': rider,
              'kind': 'announcement', 'viewerRelation': 'recipient', 'body': 'Regroup at the cafe', 'createdAt': '2026-12-15T09:10:00.000Z'},
          ]});
        }
        if (request.url.path == '$base/participants') {
          return json({'others': 0, 'participants': [{'accountId': rider, 'displayName': 'Rohan Mehta', 'role': 'Leader'}]});
        }
        if (request.method == 'POST') throw http.ClientException('offline');
        return json({'statusCode': 404}, 404);
      }));
      final chat = RideChat(api: client, communityId: c, rideId: r, identity: 'acct', queue: queue);
      await chat.loadDrafts();
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: RideChatScreen(chat: chat, rideTitle: 'Sunday Hills Ride',
        canAnnounce: true)));
      await tester.pumpAndSettle();
      return chat;
    }

    testWidgets('discarding an unsent message asks first; Keep keeps it (4.9)', (tester) async {
      final chat = await openChat(tester, drafts: [ChatDraft(requestKey: 'c1111111-1111-4111-8111-111111111111',
        text: 'Back on the road', announcement: false, createdAt: DateTime.utc(2026, 12, 15, 9, 50))]);
      expect(find.text('Back on the road'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Discard this message?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Keep'));
      await tester.pumpAndSettle();
      expect(chat.drafts, hasLength(1));
      expect(find.text('Back on the road'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Discard'));
      await tester.pumpAndSettle();
      final confirm = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Discard').last);
      expect(confirm.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground);
      await tester.tap(find.widgetWithText(TextButton, 'Discard').last);
      await tester.pumpAndSettle();
      expect(chat.drafts, isEmpty);
      expect(find.text('Back on the road'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    testWidgets('an announcement is an ink card that names the Leader, with the crown (4.9)', (tester) async {
      await openChat(tester, announcement: true);
      expect(find.textContaining('Announcement from Rohan Mehta'), findsOneWidget);
      final card = tester.widget<Material>(find.ancestor(of: find.text('Regroup at the cafe'), matching: find.byType(Material)).first);
      expect(card.color, GColors.light.ink);
      expect(find.descendant(of: find.ancestor(of: find.text('Regroup at the cafe'), matching: find.byType(Material)).first,
        matching: find.byType(Crown)), findsOneWidget);
      expect(find.text('Leader only'), findsOneWidget, reason: 'announcements stay Leader-only');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
