import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/home_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/sheets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const accountId = '33333333-3333-4333-8333-333333333333';
const live = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// One community the rider is a Member of. [joinedLive] adds a live ride the rider joined; [session401] refuses everything.
ApiClient api({bool joinedLive = false, bool session401 = false, List<String>? seen}) => ApiClient(baseUrl: 'https://api.test',
  tokenProvider: () => 'token', client: MockClient((request) async {
    seen?.add('${request.method} ${request.url.path}');
    if (session401) return json({'statusCode': 401}, 401);
    return switch ((request.method, request.url.path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': accountId}),
      ('GET', '/v1/me/communities') => json({'communities': [
        {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 12}], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/rides') => json({'role': 'Member', 'rides': [
        if (joinedLive) {'id': live, 'communityId': mountain, 'mode': 'immediate', 'scheduledFor': null, 'title': 'Riverside Cycle',
          'vehicleType': 'motorcycle', 'state': 'active', 'createdAt': '2026-12-15T08:00:00.000Z',
          'startedAt': '2026-12-15T09:00:00.000Z', 'endedAt': null, 'joined': true, 'participantCount': 3},
      ], 'nextCursor': null}),
      ('GET', '/v1/communities/$mountain/rides/history') => json({'role': 'Member', 'rides': [], 'nextCursor': null}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

class Shell {
  final selected = <AppTab>[];
  int creates = 0;
}

Future<Shell> open(WidgetTester tester, ApiClient client, {AuthController? auth}) async {
  final shell = Shell();
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: auth ?? AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (tab, {RidesFilter? rides}) => shell.selected.add(tab), createCommunity: () => shell.creates++,
      child: const Scaffold(body: HomeScreen())))));
  await tester.pumpAndSettle();
  return shell;
}

void main() {
  testWidgets('a Member who taps Create Ride learns that Leaders plan rides, and stays on Home (4.3)', (tester) async {
    final shell = await open(tester, api());
    await tester.tap(find.text('Create Ride'));
    await tester.pumpAndSettle();

    expect(find.text('Leaders plan the rides.'), findsOneWidget);
    expect(shell.selected, isEmpty, reason: 'the tab no longer switches silently');

    await tester.tap(find.widgetWithText(FilledButton, 'Create a community'));
    await tester.pumpAndSettle();
    expect(shell.selected, [AppTab.groups]);
    expect(shell.creates, 1);
    expect(find.text('Leaders plan the rides.'), findsNothing);
  });

  testWidgets('Plan on an empty Home opens the same sheet, and Go to Groups switches tabs', (tester) async {
    final shell = await open(tester, api());
    expect(find.text('No rides planned yet'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Plan'));
    await tester.pumpAndSettle();
    expect(find.text('Leaders plan the rides.'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Go to Groups'));
    await tester.pumpAndSettle();
    expect(shell.selected, [AppTab.groups]);
    expect(shell.creates, 0);
  });

  testWidgets('locked PTT and SOS open a sheet that says they work on live rides, with the emergency line (4.6, page 14)',
      (tester) async {
    final seen = <String>[];
    final shell = await open(tester, api(seen: seen));
    final before = seen.length;
    expect(find.text('PTT and SOS turn on when you join a live ride. In an emergency, call your local emergency number.'),
      findsOneWidget);

    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.text('SOS works on live rides'), findsOneWidget);
    expect(find.text('It alerts the riders who joined the same live ride. You are not in one right now, so nobody would see it.'),
      findsOneWidget);
    expect(find.text('In an emergency, call your local emergency number.'), findsOneWidget);
    expect(seen.length, before, reason: 'a locked SOS sends nothing');
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('SOS works on live rides'), findsNothing);
    expect(shell.selected, isEmpty);

    await tester.tap(find.text('PTT'));
    await tester.pumpAndSettle();
    expect(find.text('PTT works on live rides'), findsOneWidget);
    expect(find.text('In an emergency, call your local emergency number.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'See upcoming rides'));
    await tester.pumpAndSettle();
    expect(shell.selected, [AppTab.rides], reason: 'the way forward is a live ride from Rides');
    expect(seen.length, before, reason: 'a locked PTT sends nothing');

    // Locked tiles keep their full-contrast label: nothing is faded.
    expect(find.byType(Opacity), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
  });

  testWidgets('while rides load, Home keeps its shape with grey blocks and says it is loading (page 12)', (tester) async {
    final pending = Completer<http.Response>();
    final client = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
      client: MockClient((request) => pending.future));
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
      home: ShellScope(select: (tab, {RidesFilter? rides}) {}, child: const Scaffold(body: HomeScreen())))));
    await tester.pump();
    expect(find.bySemanticsLabel('Loading your rides…'), findsOneWidget);
    expect(find.byType(SkeletonBlock), findsWidgets);
    expect(find.text('Create Ride'), findsNothing, reason: 'the quick actions are grey blocks until rides load');
    pending.complete(json({'statusCode': 503}, 503));
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonBlock), findsNothing);
    expect(find.text('Rides unavailable'), findsOneWidget);
    expect(find.text('Create Ride'), findsOneWidget);
  });

  testWidgets('the poster runs behind the status bar, and the content sheet overlaps its foot', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: api(joinedLive: true)), child: MaterialApp(theme: buildTheme(),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 44)),
        child: child!),
      home: ShellScope(select: (tab, {RidesFilter? rides}) {}, child: const Scaffold(body: HomeScreen())))));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(Poster)).dy, 0);
    expect(tester.getTopLeft(find.text('Rider')).dy, greaterThan(44), reason: 'the greeting sits below the status bar');
    // The bell, the name and the ride stay separate for screen readers.
    expect(tester.getSemantics(find.bySemanticsLabel('Ride updates')).flagsCollection.isHeader, isFalse);
    expect(tester.getSemantics(find.text('Rider')).label, 'Rider');
    expect(tester.getBottomLeft(find.byType(Poster)).dy, greaterThan(tester.getTopLeft(find.text('Create Ride')).dy - 60));
  });

  testWidgets('during a live ride the poster turns live, PTT and SOS unlock, and the map stays an illustration', (tester) async {
    await open(tester, api(joinedLive: true));
    expect(find.text('Happening now'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('You and 2 others joined'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    expect(find.text('SOS alerts your ride, not emergency services. In an emergency, call your local emergency number.'),
      findsOneWidget);
    // No rider pin, avatar or count on Home's map.
    expect(find.byIcon(Icons.navigation), findsNothing);
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.textContaining('nearby'), findsNothing);
  });

  testWidgets('a 401 on Home asks the rider to sign in again, locks every quick action, and signs out (4.2)', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    late final AuthController auth;
    final client = api(session401: true);
    auth = AuthController(api: client);
    await open(tester, client, auth: auth);

    expect(find.text('Your session ended.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in again'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNWidgets(5), reason: 'the card and all four quick actions');
    expect(find.text('In an emergency, call your local emergency number.'), findsOneWidget);

    await tester.tap(find.text('Create Ride'));
    await tester.pump();
    expect(find.text('Sign in again to plan a ride.'), findsOneWidget);
    expect(find.text('Leaders plan the rides.'), findsNothing);
  });

  testWidgets('the tab bar marks the selected tab for screen readers and in brand colour', (tester) async {
    AppTab? picked;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(bottomNavigationBar: GroupifyTabBar(current: AppTab.rides,
      onSelect: (tab) => picked = tab))));
    expect(tester.getSemantics(find.bySemanticsLabel('Rides')), isSemantics(isSelected: true, isButton: true, label: 'Rides'));
    expect(tester.widget<Text>(find.text('Rides')).style!.color, AppColors.brand);
    expect(tester.widget<Text>(find.text('Home')).style!.color, GColors.light.textMuted);
    expect(tester.getSize(find.bySemanticsLabel('Home')).height, greaterThanOrEqualTo(44));
    await tester.tap(find.text('Groups'));
    expect(picked, AppTab.groups);
  });
}
