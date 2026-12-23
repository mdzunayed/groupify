import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/account_closure_screen.dart';
import 'package:groupify/screens/profile_screen.dart';
import 'package:groupify/screens/saved_routes_screen.dart';
import 'package:groupify/screens/settings_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/code_cells.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/ride_art.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

const profile = {'displayName': 'Zunayed Ahmed', 'riderType': 'motorcycle', 'vehicleDescription': null};

/// The routes Profile, Settings and Saved Routes read. [conflict] makes saving the details fail as when they changed on
/// another device.
class Server {
  Server({this.communities = const [], this.conflict = false});
  final List<Map<String, Object?>> communities;
  bool conflict;
  final requests = <http.Request>[];

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests.add(request);
    return switch ((request.method, request.url.path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
      ('GET', '/v1/me/profile') => json(profile, 200, {'etag': '"profile-1"'}),
      ('PATCH', '/v1/me/profile') => conflict ? json({'statusCode': 412}, 412) : json(profile, 200, {'etag': '"profile-2"'}),
      ('GET', '/v1/me/communities') => json({'communities': communities, 'nextCursor': null}),
      ('GET', '/v1/me/routes') => json({'routes': [
        {'id': '11111111-1111-4111-8111-111111111111', 'name': 'Cafe run', 'createdAt': '2026-12-16T08:00:00.000Z',
          'destination': {'latitude': 23.8, 'longitude': 90.4, 'name': 'Lakeview Point'}, 'breakpoints': [], 'road': null},
      ]}),
      _ => json({'statusCode': 404}, 404),
    };
  }));
}

Future<void> pump(WidgetTester tester, Server server, Widget screen, {Size size = const Size(430, 1400)}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: server.api()), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Profile shows initials over the art, reads unknown stats as not available, and shows a patch for each group',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, Server(communities: [
      {'id': '44444444-4444-4444-8444-444444444444', 'name': 'Mountain Riders', 'role': 'Leader'},
      {'id': '55555555-5555-4555-8555-555555555555', 'name': 'City Cyclists', 'role': 'Member'},
    ]), const ProfileScreen());
    expect(find.text('ZA'), findsOneWidget);
    // Settings is the round button on the art, as well as its row in the menu.
    expect(find.descendant(of: find.byType(HeroHeader), matching: find.byWidgetPredicate((w) => w is RoundIcon && w.label == 'Settings')),
      findsOneWidget);
    expect(find.bySemanticsLabel('Settings'), findsNWidgets(2));
    expect(find.text('Your patches'), findsOneWidget);
    expect(find.byType(ClubPatch), findsNWidgets(2));
    expect(find.bySemanticsLabel('Mountain Riders patch'), findsOneWidget);
    expect(find.bySemanticsLabel('City Cyclists patch'), findsOneWidget);
    // No ride statistics came back, so the distance is unknown and says so.
    expect(find.bySemanticsLabel('Distance: not available'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Profile shows no patches row for a rider in no group', (tester) async {
    await pump(tester, Server(), const ProfileScreen());
    expect(find.text('Your patches'), findsNothing);
    expect(find.byType(ClubPatch), findsNothing);
  });

  testWidgets('Settings labels its fields above them, and a save refused by another device stays on the page until Reload',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final server = Server(conflict: true);
    await pump(tester, server, SettingsScreen(pickPhoto: () async => null, lifecycle: true));
    expect(find.text('Rider name'), findsOneWidget);
    expect(find.text('You ride'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Rider name')), findsOneWidget, reason: 'the label is read with its field');
    expect(find.text('Sign out works offline too.'), findsOneWidget);
    expect(find.text('Your account'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Save details'));
    await tester.pumpAndSettle();
    expect(find.text('Changed on another device'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    final loads = server.requests.where((r) => r.method == 'GET' && r.url.path == '/v1/me/profile').length;

    server.conflict = false;
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.method == 'GET' && r.url.path == '/v1/me/profile').length, loads + 1);
    expect(find.text('Changed on another device'), findsNothing);
    semantics.dispose();
  });

  testWidgets('Saved Routes names each route in Barlow, and its delete button is 44 px and asks first in red', (tester) async {
    await pump(tester, Server(), const SavedRoutesScreen());
    expect(tester.widget<Text>(find.text('Cafe run')).style?.fontFamily, AppText.barlow);
    final delete = find.byTooltip('Delete Cafe run');
    expect(tester.getSize(delete).height, greaterThanOrEqualTo(44));
    await tester.tap(delete);
    await tester.pumpAndSettle();
    final button = tester.widget<TextButton>(find.widgetWithText(TextButton, 'Delete'));
    expect(button.style?.foregroundColor?.resolve({}), GColors.light.dangerText);
    expect(button.style?.backgroundColor?.resolve({}), GColors.light.dangerBackground);
  });

  group('account closure', () {
    Future<void> openClosure(WidgetTester tester, NavigatorObserver observer, Server server) async {
      await tester.binding.setSurfaceSize(const Size(430, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(AuthScope(auth: AuthController(api: server.api()), child: MaterialApp(theme: buildTheme(),
        navigatorObservers: [observer],
        home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(child: const Text('Open'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const AccountClosureScreen(closure: AccountClosure.delete))))))))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('asks "Leaving the group for good?" and Keep my account leaves without sending anything', (tester) async {
      final observer = _Pops();
      final server = Server();
      await openClosure(tester, observer, server);
      expect(find.text('Leaving the group for good?'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Keep my account'));
      await tester.pumpAndSettle();
      expect(find.byType(AccountClosureScreen), findsNothing);
      expect(observer.pops, 1);
      expect(server.requests, isEmpty);
    });
  });

  testWidgets('the code is drawn as six boxes over one field, which shows each digit typed', (tester) async {
    final semantics = tester.ensureSemantics();
    final code = TextEditingController();
    addTearDown(code.dispose);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Padding(padding: const EdgeInsets.all(16),
      child: CodeCells(controller: code, label: 'Enter the 6-digit code')))));
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '222');
    await tester.pump();
    expect(find.text('2'), findsNWidgets(3));
    expect(find.bySemanticsLabel(RegExp('^Enter the 6-digit code')), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.autofillHints, contains(AutofillHints.oneTimeCode));
    expect(field.maxLength, 6);
    semantics.dispose();
  });
}

class _Pops extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;
}
