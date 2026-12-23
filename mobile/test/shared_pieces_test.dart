import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/member_avatar.dart';
import 'package:groupify/widgets/ride_art.dart';
import 'package:groupify/widgets/road_sign.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const accountId = '11111111-1111-4111-8111-111111111111';
const challenge = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
final token = 'T' * 43;
const sessionKey = 'groupify.session';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A server that signs in, and answers logout with [logout] (a status, or null to drop the connection).
class SessionServer {
  SessionServer({this.logout = 204});
  final int? logout;
  final seen = <String>[];

  /// What this phone held when the logout request went out.
  String? storedAtLogout;
  AuthStatus? statusAtLogout;
  late AuthController auth;

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => auth.token, client: MockClient((request) async {
    seen.add('${request.method} ${request.url.path} ${request.headers['Authorization'] ?? ''}');
    switch ((request.method, request.url.path)) {
      case ('POST', '/v1/auth/verify'):
        return json({'accessToken': token, 'account': {'accountId': accountId, 'username': 'zunayed', 'displayName': 'Zunayed'}});
      case ('POST', '/v1/auth/logout'):
        storedAtLogout = await const FlutterSecureStorage().read(key: sessionKey);
        statusAtLogout = auth.status;
        final status = logout;
        if (status == null) throw http.ClientException('offline');
        return status == 204 ? http.Response('', 204) : json({'statusCode': status}, status);
    }
    return json({'statusCode': 404}, 404);
  }));
}

Future<AuthController> signedIn(SessionServer server, [Map<String, String> stored = const {}]) async {
  FlutterSecureStorage.setMockInitialValues({...stored});
  server.auth = AuthController(api: server.api());
  await server.auth.verify(challenge, '222222');
  return server.auth;
}

Ride ride(RideState state, {DateTime? scheduledFor}) => Ride(id: 'r-1', communityId: 'c-1', name: 'Hill run',
  scheduled: scheduledFor != null, scheduledFor: scheduledFor, state: state, createdAt: DateTime(2027, 1, 2),
  startedAt: state == RideState.draft ? null : DateTime(2027, 1, 3), endedAt: state == RideState.completed ? DateTime(2027, 1, 3, 4) : null,
  joined: false);

void main() {
  group('sign out (4.1)', () {
    test('clears the stored token and the session before asking the server to revoke the old token', () async {
      final server = SessionServer();
      final auth = await signedIn(server);
      expect(await const FlutterSecureStorage().read(key: sessionKey), token);

      await auth.signOut();
      await pumpEventQueue();

      expect(auth.status, AuthStatus.signedOut);
      expect(auth.token, isNull);
      expect(await const FlutterSecureStorage().read(key: sessionKey), isNull);
      expect(server.seen.last, 'POST /v1/auth/logout Bearer $token');
      expect(server.storedAtLogout, isNull, reason: 'the token is gone from the phone before logout is sent');
      expect(server.statusAtLogout, AuthStatus.signedOut);
    });

    for (final (name, status) in [('a 401', 401), ('a network error', null), ('a server error', 503)]) {
      test('still signs out when logout meets $name', () async {
        final server = SessionServer(logout: status);
        final auth = await signedIn(server);
        await auth.signOut();
        await pumpEventQueue();
        expect(auth.status, AuthStatus.signedOut);
        expect(await const FlutterSecureStorage().read(key: sessionKey), isNull);
      });
    }
  });

  group('an ended session (4.2)', () {
    test('endSession forgets the session and this account\'s rows, and leaves a note for log in', () async {
      final server = SessionServer();
      final auth = await signedIn(server, {'groupify.sos.v1.$accountId.c1.r1': 'mine', 'other.app.key': 'kept'});

      await auth.endSession();

      expect(auth.status, AuthStatus.signedOut);
      expect(auth.notice?.reason, SignedOutReason.sessionEnded);
      final left = await const FlutterSecureStorage().readAll();
      expect(left.containsKey(sessionKey), isFalse);
      expect(left.containsKey('groupify.sos.v1.$accountId.c1.r1'), isFalse);
      expect(left['other.app.key'], 'kept');
      expect(server.seen.where((line) => line.contains('logout')), isEmpty, reason: 'the server already refused this token');
    });

    testWidgets('a 401 offers "Sign in again" in place of Retry, and it signs the rider out', (tester) async {
      final server = SessionServer();
      final auth = await tester.runAsync(() => signedIn(server));
      var retried = 0;
      await tester.pumpWidget(AuthScope(auth: auth!, child: MaterialApp(theme: buildTheme(), home: Scaffold(body: ListView(children: [
        InlineState.forError(ApiException(ApiFailure.authentication, 401), title: 'Rides unavailable', onRetry: () => retried++),
      ])))));

      expect(find.text('Your session ended'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Sign in again'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);

      await tester.tap(find.text('Sign in again'));
      await tester.runAsync(pumpEventQueue);
      expect(retried, 0);
      expect(auth.status, AuthStatus.signedOut);
      expect(auth.notice?.reason, SignedOutReason.sessionEnded);
    });

    testWidgets('other failures keep Retry on an amber notice', (tester) async {
      var retried = 0;
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: InlineState.forError(
        ApiException(ApiFailure.network), title: 'Rides unavailable', onRetry: () => retried++))));
      expect(find.text('Rides unavailable'), findsOneWidget);
      expect(find.text(ApiException(ApiFailure.network).message), findsOneWidget);
      final box = tester.widget<Container>(find.ancestor(of: find.text('Rides unavailable'), matching: find.byType(Container)).last);
      expect((box.decoration! as BoxDecoration).color, GColors.light.noticeBackground);
      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      expect(retried, 1);
    });
  });

  group('artwork', () {
    testWidgets('every SVG in assets/art loads and parses', (tester) async {
      for (final asset in artAssets) {
        final source = await tester.runAsync(() => rootBundle.loadString(asset));
        expect(source, contains('<svg'), reason: asset);
        final picture = await tester.runAsync(() => vg.loadPicture(SvgStringLoader(source!), null));
        expect(picture!.size.isEmpty, isFalse, reason: asset);
        picture.picture.dispose();
      }
    });

    test('a ride and a community always get the same art', () {
      expect(RideArt.assetFor('ride-42'), RideArt.assetFor('ride-42'));
      expect(roadScenes.map((scene) => 'assets/art/roads/$scene.svg'), contains(RideArt.assetFor('ride-42')));
      expect(patchSvg('community-7'), patchSvg('community-7'));
      final kinds = {for (var i = 0; i < 64; i++) patchParts('c-$i')};
      expect(kinds.length, greaterThan(8), reason: 'patches vary across communities');
      // UUIDs that differ in only a few characters still get different patches and roads.
      final uuids = [for (var d = 1; d <= 9; d++) '$d$d$d$d$d$d$d$d-$d$d$d$d-4$d$d$d-8$d$d$d-$d$d$d$d$d$d$d$d$d$d$d$d'];
      expect({for (final id in uuids) patchParts(id)}.length, greaterThanOrEqualTo(7));
      expect({for (final id in uuids) RideArt.assetFor(id)}.length, greaterThanOrEqualTo(4));
    });

    testWidgets('each generated patch parses and is labelled with the community', (tester) async {
      for (var i = 0; i < 24; i++) {
        final picture = await tester.runAsync(() => vg.loadPicture(SvgStringLoader(patchSvg('c-$i')), null));
        expect(picture!.size.isEmpty, isFalse);
        picture.picture.dispose();
      }
      await tester.pumpWidget(const MaterialApp(home: ClubPatch(id: 'c-1', name: 'Dhaka Riders')));
      expect(find.bySemanticsLabel('Dhaka Riders patch'), findsOneWidget);
    });
  });

  group('signs and plates', () {
    test('say the state and the day in words', () {
      expect(plateLabel(ride(RideState.draft, scheduledFor: DateTime(2027, 1, 24, 7))), 'Planned, Sunday 24 January');
      expect(plateLabel(ride(RideState.active)), 'Live now');
      expect(plateLabel(ride(RideState.draft)), contains('starts when the group is ready'));
      expect(signColor(RideState.draft), AppColors.brand);
      expect(signColor(RideState.active), GColors.light.successText);
      expect(signColor(RideState.completed), AppColors.finished);
    });

    testWidgets('a plate shows the date and fits at large text sizes', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
        child: Scaffold(body: Center(child: RidePlate(ride: ride(RideState.draft, scheduledFor: DateTime(2027, 1, 24, 7))))))));
      expect(find.text('24'), findsOneWidget);
      expect(find.bySemanticsLabel('Planned, Sunday 24 January'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('initials come from the rider\'s own name, never invented', () {
    expect(memberInitials('Rohan Mahmud'), 'RM');
    expect(memberInitials('  tasnim  '), 'T');
    expect(memberInitials('Md Abdul Karim'), 'MK');
    expect(memberInitials(''), isNull);
    expect(memberInitials(null), isNull);
  });

  testWidgets('a locked quick action keeps a full-contrast label, is not faded, and explains on tap', (tester) async {
    var explained = 0;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Center(child: SizedBox(width: 90,
      child: QuickAction(icon: Icons.mic_none, label: 'PTT', locked: true, onTap: () => explained++))))));
    expect(find.byType(Opacity), findsNothing);
    expect(tester.widget<Text>(find.text('PTT')).style!.color, GColors.light.text);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.bySemanticsLabel('PTT'), findsOneWidget);
    await tester.tap(find.text('PTT'));
    expect(explained, 1);
  });

  testWidgets('selected tabs are ink and keep their selected state', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Column(children: [
      SegmentTabs<int>(options: const [(0, 'Upcoming'), (1, 'Past')], value: 0, onChanged: (_) {}),
      ChipTabs<int>(options: const [(0, 'Overview'), (1, 'Members')], value: 1, onChanged: (_) {}),
    ]))));
    expect(tester.getSemantics(find.text('Upcoming')), isSemantics(isSelected: true, isButton: true, label: 'Upcoming'));
    expect(tester.widget<Text>(find.text('Upcoming')).style!.color, Colors.white);
    expect(tester.widget<Text>(find.text('Past')).style!.color, GColors.light.textMuted);
    expect(tester.widget<Text>(find.text('Members')).style!.color, Colors.white);
    expect(tester.widget<Text>(find.text('Overview')).style!.color, GColors.light.text);
  });
}
