import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/account_data.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/account_closure_screen.dart';
import 'package:groupify/screens/settings_screen.dart';
import 'package:groupify/screens/sign_in_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const accountId = '11111111-1111-4111-8111-111111111111';
const otherAccount = '22222222-2222-4222-8222-222222222222';
const challenge = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const password = 'correct-horse-battery';
const recoveryUntil = '2027-01-14T13:05:00.000Z';
final token = 'T' * 43;
final until = fullDateTime(DateTime.parse(recoveryUntil).toLocal());

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// The authentication routes of a development server with the account lifecycle switched on.
class AuthServer {
  final requests = <http.Request>[];
  bool sessionValid = true;
  bool lifecycle = true;

  /// When set, the next confirm is carried out but its answer is lost on the way back.
  bool loseConfirmAnswer = false;

  Map<String, Object?> get account => {'accountId': accountId, 'username': 'zunayed', 'displayName': 'Zunayed'};

  ApiClient api(String? Function() session) => ApiClient(baseUrl: 'https://api.test', tokenProvider: session,
    client: MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      final body = request.body.isEmpty ? null : jsonDecode(request.body) as Map<String, dynamic>;
      final bearer = request.headers['Authorization'] == 'Bearer $token' && sessionValid;
      if (!lifecycle && RegExp('/(deactivation|deletion|recovery)/').hasMatch(path)) return json({'statusCode': 503}, 503);
      switch ((request.method, path)) {
        case ('POST', '/v1/auth/login'):
          return json({'challengeId': challenge});
        case ('POST', '/v1/auth/verify'):
          sessionValid = true;
          return json({'accessToken': token, 'account': account});
        case ('GET', '/v1/auth/session'):
          return bearer ? json(account) : json({'statusCode': 401}, 401);
        case ('POST', '/v1/auth/deactivation/challenge' || '/v1/auth/deletion/challenge'):
          return bearer && body!['password'] == password ? json({'challengeId': challenge}) : json({'statusCode': 401}, 401);
        case ('POST', '/v1/auth/deactivation/confirm' || '/v1/auth/deletion/confirm'):
          if (!bearer || body!['code'] != '222222') return json({'statusCode': 401}, 401);
          sessionValid = false;
          if (loseConfirmAnswer) {
            loseConfirmAnswer = false;
            throw http.ClientException('connection reset');
          }
          return path.contains('deletion')
              ? json({'deactivated': true, 'erasurePending': true, 'recoveryUntil': recoveryUntil}, 202)
              : json({'deactivated': true, 'recoveryUntil': recoveryUntil});
        case ('POST', '/v1/auth/recovery/challenge'):
          return body!['password'] == password ? json({'challengeId': challenge}) : json({'statusCode': 401}, 401);
        case ('POST', '/v1/auth/recovery/confirm'):
          return body!['code'] == '222222' ? json({'recovered': true}) : json({'statusCode': 401}, 401);
        case ('GET', '/v1/me/communities'):
          return bearer ? json({'communities': [], 'nextCursor': null}) : json({'statusCode': 401}, 401);
      }
      return json({'statusCode': 404}, 404);
    }));
}

/// A signed-in controller over [server], with [stored] as the phone's encrypted storage.
Future<AuthController> signedIn(AuthServer server, Map<String, String> stored) async {
  FlutterSecureStorage.setMockInitialValues(stored);
  late final AuthController auth;
  auth = AuthController(api: server.api(() => auth.token));
  await auth.verify(challenge, '222222');
  return auth;
}

/// Rows a pending SOS keeps for this account and for another account that once used the phone.
Map<String, String> phoneRows() => {
  'groupify.sos.v1.$accountId.c1.r1': 'mine',
  'groupify.sos.v1.$otherAccount.c1.r1': 'theirs',
  'other.app.key': 'kept',
};

void main() {
  group('API', () {
    test('deactivation and deletion send the password, then the code, with the session', () async {
      final server = AuthServer();
      final api = server.api(() => token);
      expect(await api.startDeactivation(password), challenge);
      final start = server.requests.single;
      expect(start.headers['Authorization'], 'Bearer $token');
      expect(start.headers['Content-Type'], startsWith('application/json'));
      expect(jsonDecode(start.body), {'password': password});
      expect(await api.confirmDeactivation(challenge, '222222'), DateTime.parse(recoveryUntil).toLocal());
      expect(jsonDecode(server.requests.last.body), {'challengeId': challenge, 'code': '222222'});

      server.sessionValid = true;
      expect(await api.startDeletion(password), challenge);
      expect(server.requests.last.url.path, '/v1/auth/deletion/challenge');
      expect(await api.confirmDeletion(challenge, '222222'), DateTime.parse(recoveryUntil).toLocal());
    });

    test('recovery sends no session and issues none', () async {
      final server = AuthServer();
      final api = server.api(() => token);
      expect(await api.startRecovery('zunayed', password), challenge);
      await api.confirmRecovery(challenge, '222222');
      for (final request in server.requests) {
        expect(request.headers.containsKey('Authorization'), isFalse);
      }
      expect(jsonDecode(server.requests.first.body), {'username': 'zunayed', 'password': password});
    });

    test('answers outside the contract are refused', () async {
      Future<void> refuses(Object body, Future<Object?> Function(ApiClient api) call, [int status = 200]) async {
        final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => token,
          client: MockClient((_) async => json(body, status)));
        await expectLater(call(api), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.protocol)));
      }

      await refuses({'challengeId': 'not-a-uuid'}, (api) => api.startDeactivation(password));
      await refuses({'deactivated': false, 'recoveryUntil': recoveryUntil}, (api) => api.confirmDeactivation(challenge, '222222'));
      await refuses({'deactivated': true, 'recoveryUntil': recoveryUntil, 'extra': 1}, (api) => api.confirmDeactivation(challenge, '222222'));
      await refuses({'deactivated': true, 'recoveryUntil': 'soon'}, (api) => api.confirmDeactivation(challenge, '222222'));
      await refuses({'deactivated': true, 'recoveryUntil': recoveryUntil}, (api) => api.confirmDeletion(challenge, '222222'), 202);
      await refuses({'recovered': true, 'accessToken': token}, (api) => api.confirmRecovery(challenge, '222222'));
    });
  });

  group('AuthController', () {
    test('deactivation signs out and removes what the phone kept for that account only', () async {
      final stored = phoneRows();
      final server = AuthServer();
      final auth = await signedIn(server, stored);
      expect(stored['groupify.session'], token);
      expect(stored['groupify.account'], accountId);

      await auth.confirmDeactivation(challenge, '222222');
      expect(auth.status, AuthStatus.signedOut);
      expect(auth.notice!.reason, SignedOutReason.deactivated);
      expect(auth.notice!.recoveryUntil, DateTime.parse(recoveryUntil).toLocal());
      expect(stored, {'groupify.sos.v1.$otherAccount.c1.r1': 'theirs', 'other.app.key': 'kept'});
    });

    test('a deletion request does the same and says erasure follows the deadline', () async {
      final stored = phoneRows();
      final auth = await signedIn(AuthServer(), stored);
      await auth.confirmDeletion(challenge, '222222');
      expect(auth.notice!.reason, SignedOutReason.deletionRequested);
      expect(stored.keys, isNot(contains('groupify.sos.v1.$accountId.c1.r1')));
      expect(stored.keys, isNot(contains('groupify.session')));
    });

    test('a wrong code keeps the rider signed in and the rows in place', () async {
      final stored = phoneRows();
      final auth = await signedIn(AuthServer(), stored);
      await expectLater(auth.confirmDeactivation(challenge, '123456'),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.authentication)));
      expect(auth.status, AuthStatus.signedIn);
      expect(stored['groupify.sos.v1.$accountId.c1.r1'], 'mine');
      expect(stored['groupify.session'], token);
    });

    test('a retry after a lost answer finds the session revoked and signs out', () async {
      final stored = phoneRows();
      final server = AuthServer()..loseConfirmAnswer = true;
      final auth = await signedIn(server, stored);
      await expectLater(auth.confirmDeactivation(challenge, '222222'),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.network)));
      expect(auth.status, AuthStatus.signedIn);

      await auth.confirmDeactivation(challenge, '222222');
      expect(auth.status, AuthStatus.signedOut);
      expect(auth.notice!.reason, SignedOutReason.sessionEnded);
      expect(auth.notice!.recoveryUntil, isNull);
      expect(stored.keys, isNot(contains('groupify.sos.v1.$accountId.c1.r1')));
    });

    test('a revoked session found at start removes that account\'s rows', () async {
      final stored = {...phoneRows(), 'groupify.session': token, 'groupify.account': accountId};
      FlutterSecureStorage.setMockInitialValues(stored);
      final server = AuthServer()..sessionValid = false;
      late final AuthController auth;
      auth = AuthController(api: server.api(() => auth.token));
      await auth.restore();
      expect(auth.status, AuthStatus.signedOut);
      expect(stored, {'groupify.sos.v1.$otherAccount.c1.r1': 'theirs', 'other.app.key': 'kept'});
    });

    test('a 401 during a session signs the rider out once the server confirms the session ended', () async {
      final stored = phoneRows();
      final server = AuthServer();
      final auth = await signedIn(server, stored);
      await auth.api.communities();
      expect(auth.status, AuthStatus.signedIn);

      server.sessionValid = false;
      // Every tab fails at once; one session check serves them all.
      final failures = await Future.wait([for (var i = 0; i < 3; i++) auth.api.communities().then<Object?>((_) => null, onError: (Object e) => e)]);
      expect(failures, everyElement(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.authentication)));
      await pumpEventQueue();
      expect(server.requests.where((r) => r.url.path == '/v1/auth/session'), hasLength(1));
      expect(auth.status, AuthStatus.signedOut);
      expect(auth.notice!.reason, SignedOutReason.sessionEnded);
      expect(auth.token, isNull);
      expect(stored.keys, isNot(contains('groupify.session')));
      expect(stored.keys, isNot(contains('groupify.sos.v1.$accountId.c1.r1')));
    });

    test('a 401 for a wrong password keeps the session', () async {
      final server = AuthServer();
      final auth = await signedIn(server, phoneRows());
      await expectLater(auth.startDeactivation('wrong-password'), throwsA(isA<ApiException>()));
      await pumpEventQueue();
      expect(server.requests.where((r) => r.url.path == '/v1/auth/session'), hasLength(1));
      expect(auth.status, AuthStatus.signedIn);
      expect(auth.notice, isNull);
    });

    test('a cleanup cut short is finished at the next start', () async {
      final stored = {...phoneRows(), 'groupify.cleanup': accountId};
      FlutterSecureStorage.setMockInitialValues(stored);
      late final AuthController auth;
      auth = AuthController(api: AuthServer().api(() => auth.token));
      await auth.restore();
      expect(stored, {'groupify.sos.v1.$otherAccount.c1.r1': 'theirs', 'other.app.key': 'kept'});
    });

    test('a browser keeps the session token for its tab only', () {
      expect(sessionTokenStorage.webOptions.useSessionStorage, isTrue);
    });

    test('clearAccountData matches the account id, not other text', () async {
      final stored = {'groupify.sos.v1.$accountId.c.r': '1', 'groupify.chat.v1.$accountId': '2', 'groupify.sos.v1.$otherAccount.c.r': '3',
        'elsewhere.$accountId': '4'};
      FlutterSecureStorage.setMockInitialValues(stored);
      await clearAccountData(accountId);
      expect(stored.keys, ['groupify.sos.v1.$otherAccount.c.r', 'elsewhere.$accountId']);
    });
  });

  group('screens', () {
    Future<AuthController> pumpApp(WidgetTester tester, AuthServer server, {bool lifecycle = true}) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      final auth = await tester.runAsync(() => signedIn(server, phoneRows()));
      await tester.pumpWidget(AuthScope(auth: auth!, child: MaterialApp(theme: buildTheme(), home: _Gate(lifecycle: lifecycle))));
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('Deactivate account asks for the password and a code, then shows the recovery deadline', (tester) async {
      final server = AuthServer();
      final auth = await pumpApp(tester, server);
      await tester.tap(find.text('Deactivate account'));
      await tester.pumpAndSettle();
      expect(find.text('Your account, rides and shared ride data are kept.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Confirm your password'), 'wrong-password-1');
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.text('That password is not right, or your session has ended.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Confirm your password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter the code for zunayed.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '222222');
      await tester.tap(find.widgetWithText(FilledButton, 'Deactivate account'));
      await tester.pumpAndSettle();

      expect(auth.status, AuthStatus.signedOut);
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(AccountClosureScreen), findsNothing);
      expect(find.text('Account deactivated'), findsOneWidget);
      expect(find.textContaining('You can recover your account until $until'), findsOneWidget);
      expect(find.text('Recover a deactivated account'), findsOneWidget);
    });

    testWidgets('Delete account requests deletion and shows when erasure follows', (tester) async {
      final server = AuthServer();
      await pumpApp(tester, server);
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(find.text('Your personal data is deleted after the 30-day recovery period. Deletion is not immediate.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '222222');
      await tester.tap(find.widgetWithText(FilledButton, 'Request deletion'));
      await tester.pumpAndSettle();
      expect(server.requests.last.url.path, '/v1/auth/deletion/confirm');
      expect(find.text('Deletion requested'), findsOneWidget);
      expect(find.textContaining('Your personal data will be deleted after $until'), findsOneWidget);
    });

    testWidgets('a server without the lifecycle routes is named, not blamed on the rider', (tester) async {
      final server = AuthServer()..lifecycle = false;
      await pumpApp(tester, server);
      await tester.tap(find.text('Deactivate account'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Deactivation is not available on this server right now.'), findsOneWidget);
    });

    testWidgets('Settings hides the closing rows unless the build enables them', (tester) async {
      await pumpApp(tester, AuthServer(), lifecycle: false);
      expect(find.text('Deactivate account'), findsNothing);
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Sign out'), findsOneWidget);
    });

    testWidgets('a deactivated account is recovered from the log in screen, then the rider logs in again', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      FlutterSecureStorage.setMockInitialValues({});
      final server = AuthServer();
      late final AuthController auth;
      auth = AuthController(api: server.api(() => auth.token))
        ..notice = SignedOutNotice(SignedOutReason.deactivated, DateTime.parse(recoveryUntil).toLocal());
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: const SignInScreen(lifecycle: true))));
      // Straight after deactivation the log in form opens with the deadline, not the welcome page.
      expect(find.text('Log in to Groupify'), findsOneWidget);
      expect(find.text('Account deactivated'), findsOneWidget);
      await tester.tap(find.text('Recover a deactivated account'));
      await tester.pumpAndSettle();
      expect(find.text('Recover your account'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Username'), 'zunayed');
      await tester.enterText(find.widgetWithText(TextField, 'Password'), 'wrong-password-1');
      await tester.tap(find.widgetWithText(FilledButton, 'Continue recovery'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Recovery could not start.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Continue recovery'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm recovery'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '222222');
      await tester.tap(find.widgetWithText(FilledButton, 'Restore account'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm recovery'), findsNothing);
      expect(find.text('Account restored'), findsOneWidget);
      expect(find.text('Account deactivated'), findsNothing);
      expect(auth.notice, isNull);
      expect(find.text('Log in to Groupify'), findsOneWidget);
      expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Password')).controller!.text, isEmpty);
      expect(auth.status, isNot(AuthStatus.signedIn));
      expect(server.requests.map((r) => r.url.path), isNot(contains('/v1/auth/verify')));
    });

    testWidgets('without the lifecycle build flag the log in screen offers no recovery', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      FlutterSecureStorage.setMockInitialValues({});
      final auth = AuthController(api: AuthServer().api(() => null));
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: const SignInScreen())));
      await tester.tap(find.textContaining('Already have an account?'));
      await tester.pumpAndSettle();
      expect(find.text('Recover a deactivated account'), findsNothing);
    });
  });
}

/// Settings while signed in, the sign-in screen after.
class _Gate extends StatelessWidget {
  const _Gate({required this.lifecycle});
  final bool lifecycle;

  @override
  Widget build(BuildContext context) => AuthScope.of(context).status == AuthStatus.signedIn
      ? SettingsScreen(lifecycle: lifecycle, pickPhoto: () async => null)
      : SignInScreen(lifecycle: lifecycle);
}
