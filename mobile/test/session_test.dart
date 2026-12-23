import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/account_closure_screen.dart';
import 'package:groupify/screens/settings_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/screens/sign_in_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const accountId = '11111111-1111-4111-8111-111111111111';
final token = 'S' * 43;

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A server for a rider with no communities yet. While [sessionValid] is false every request with the session is
/// refused with 401, as after the session was revoked on another phone.
class Server {
  final requests = <String>[];
  bool sessionValid = true;

  ApiClient api(String? Function() session) => ApiClient(baseUrl: 'https://api.test', tokenProvider: session,
    client: MockClient((request) async {
      final path = request.url.path;
      requests.add('${request.method} $path');
      final bearer = request.headers['Authorization'] == 'Bearer $token' && sessionValid;
      if (path == '/v1/auth/logout') return http.Response('', 204);
      if (!bearer) return json({'statusCode': 401}, 401);
      return switch ((request.method, path)) {
        ('GET', '/v1/auth/session') => json({'accountId': accountId, 'username': 'zunayed', 'displayName': 'Zunayed'}),
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': accountId}),
        ('GET', '/v1/me/communities') => json({'communities': [], 'nextCursor': null}),
        // A wrong password on a step that asks for one is a 401 too, with the session still valid.
        ('POST', '/v1/auth/deactivation/challenge') => json({'statusCode': 401}, 401),
        _ => json({'statusCode': 404}, 404),
      };
    }));
}

/// The real app, restored from a stored session when [signedIn].
Future<AuthController> openApp(WidgetTester tester, Server server, {bool signedIn = true}) async {
  await tester.binding.setSurfaceSize(const Size(430, 932));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  FlutterSecureStorage.setMockInitialValues({if (signedIn) 'groupify.session': token});
  late final AuthController auth;
  auth = AuthController(api: server.api(() => auth.token));
  await tester.runAsync(auth.restore);
  await tester.pumpWidget(GroupifyApp(auth: auth));
  await tester.pumpAndSettle();
  return auth;
}

/// Opens a page above the tab bar, as a ride or the live ride does, with a dialog on top of it.
Future<void> openPageAboveTabs(WidgetTester tester) async {
  final root = tester.state<NavigatorState>(find.byType(Navigator).first);
  root.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Center(child: Text('Ride page')))));
  await tester.pumpAndSettle();
  showDialog<void>(context: tester.element(find.text('Ride page')), builder: (_) => const AlertDialog(title: Text('Leave ride?')));
  await tester.pumpAndSettle();
  expect(find.text('Leave ride?'), findsOneWidget);
}

void main() {
  testWidgets('without a session only sign-in shows: no tab bar and no rider screens', (tester) async {
    final server = Server();
    final auth = await openApp(tester, server, signedIn: false);
    expect(auth.status, AuthStatus.signedOut);
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(find.byType(GroupifyTabBar), findsNothing);
    expect(server.requests, isEmpty, reason: 'nothing is asked of the server without a session');
  });

  testWidgets('a session the server ends mid-ride closes every page above the tabs and lands on sign-in', (tester) async {
    final server = Server();
    final auth = await openApp(tester, server);
    expect(find.byType(GroupifyTabBar), findsOneWidget);
    await openPageAboveTabs(tester);

    server.sessionValid = false;
    await tester.runAsync(() async {
      await expectLater(auth.api.communities(), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.authentication)));
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();

    expect(auth.status, AuthStatus.signedOut);
    expect(auth.token, isNull);
    expect(auth.notice!.reason, SignedOutReason.sessionEnded);
    expect(find.text('Ride page'), findsNothing);
    expect(find.text('Leave ride?'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.byType(GroupifyTabBar), findsNothing);
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('a 401 the server does not confirm as an ended session (a wrong password) keeps the rider where they are', (tester) async {
    final server = Server();
    final auth = await openApp(tester, server);
    await openPageAboveTabs(tester);

    await tester.runAsync(() async {
      await expectLater(auth.startDeactivation('wrong-password-1'), throwsA(isA<ApiException>()));
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();

    expect(server.requests, contains('GET /v1/auth/session'), reason: 'the 401 was checked');
    expect(auth.status, AuthStatus.signedIn);
    expect(find.text('Leave ride?'), findsOneWidget);
  });

  testWidgets('signing out closes pages above the tabs too', (tester) async {
    final server = Server();
    final auth = await openApp(tester, server);
    await openPageAboveTabs(tester);

    await tester.runAsync(auth.signOut);
    await tester.pumpAndSettle();

    expect(server.requests, contains('POST /v1/auth/logout'));
    expect(find.text('Ride page'), findsNothing);
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('closing the account opens above the tab bar, outside the rider tabs', (tester) async {
    final server = Server();
    FlutterSecureStorage.setMockInitialValues({'groupify.session': token});
    late final AuthController auth;
    auth = AuthController(api: server.api(() => auth.token));
    await tester.runAsync(auth.restore);
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // The Profile tab's own page stack under the tab bar, as in the shell.
    await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: Scaffold(
      body: Navigator(onGenerateRoute: (settings) => MaterialPageRoute<void>(settings: settings,
        builder: (_) => SettingsScreen(lifecycle: true, pickPhoto: () async => null))),
      bottomNavigationBar: GroupifyTabBar(current: AppTab.profile, onSelect: (_) {}),
    ))));
    await tester.pumpAndSettle();
    expect(find.byType(GroupifyTabBar), findsOneWidget);

    await tester.tap(find.text('Deactivate account'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountClosureScreen), findsOneWidget);
    expect(find.byType(GroupifyTabBar), findsNothing);
    expect(find.widgetWithText(TextField, 'Confirm your password'), findsOneWidget, reason: 'the step-up starts with the password');
  });
}
