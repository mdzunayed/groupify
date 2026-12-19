import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/auth/phone.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/account_closure_screen.dart';
import 'package:groupify/screens/phone_number_screen.dart';
import 'package:groupify/screens/sign_in_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const accountId = '11111111-1111-4111-8111-111111111111';
const challenge = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const resent = 'bbbbbbbb-bbbb-4ccc-8ddd-eeeeeeeeeeee';
const phone = '+8801712345678';
const recoveryUntil = '2027-01-14T13:05:00.000Z';
final token = 'T' * 43;
final bangladesh = phoneCountries.first;

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// The phone routes of a development server: the code is always 222222.
class PhoneServer {
  final requests = <http.Request>[];

  /// Whether the number already has an account.
  bool known = false;
  bool hasPassword = false;
  String? linked;
  int challenges = 0;

  Map<String, Object?> get account => {'accountId': accountId, 'username': 'rider_one', 'displayName': 'Rider One',
    'hasPassword': hasPassword, 'phone': ?(hasPassword ? linked : phone)};

  ApiClient api(String? Function() session) => ApiClient(baseUrl: 'https://api.test', tokenProvider: session,
    client: MockClient((request) async {
      requests.add(request);
      final body = request.body.isEmpty ? null : jsonDecode(request.body) as Map<String, dynamic>;
      final bearer = request.headers['Authorization'] == 'Bearer $token';
      switch ((request.method, request.url.path)) {
        case ('POST', '/v1/auth/phone/challenge' || '/v1/auth/phone/link/challenge' || '/v1/auth/recovery/challenge'):
          challenges += 1;
          return json({'challengeId': challenges == 1 ? challenge : resent});
        case ('POST', '/v1/auth/phone/verify'):
          if (body!['code'] != '222222') return json({'statusCode': 401}, 401);
          return known ? json({'status': 'signedIn', 'accessToken': token, 'account': account}) : json({'status': 'newAccount'});
        case ('POST', '/v1/auth/phone/register'):
          if (body!['username'] == 'taken') return json({'statusCode': 409}, 409);
          known = true;
          return json({'accessToken': token, 'account': account});
        case ('POST', '/v1/auth/phone/link/confirm'):
          if (!bearer || body!['code'] != '222222') return json({'statusCode': 401}, 401);
          linked = phone;
          return json(account);
        case ('POST', '/v1/auth/verify'):
          return json({'accessToken': token, 'account': account});
        case ('POST', '/v1/auth/deactivation/challenge'):
          return bearer && body!.isEmpty ? json({'challengeId': challenge}) : json({'statusCode': 401}, 401);
        case ('POST', '/v1/auth/deactivation/confirm'):
          return bearer && body!['code'] == '222222'
              ? json({'deactivated': true, 'recoveryUntil': recoveryUntil}) : json({'statusCode': 401}, 401);
        case ('POST', '/v1/auth/recovery/confirm'):
          return body!['code'] == '222222' ? json({'recovered': true}) : json({'statusCode': 401}, 401);
      }
      return json({'statusCode': 404}, 404);
    }));
}

Map<String, dynamic> sent(http.Request request) => jsonDecode(request.body) as Map<String, dynamic>;

void main() {
  group('phone numbers', () {
    test('local Bangladesh numbers become international ones', () {
      for (final typed in ['01712345678', '1712345678', '01712 345678', '017-1234-5678', '+8801712345678', '008801712345678', '(017) 12345678']) {
        expect(internationalPhone(bangladesh, typed), phone, reason: typed);
      }
    });

    test('Bangladesh numbers must be mobile numbers', () {
      for (final typed in ['', '0171234567', '017123456789', '01212345678', '029123456', '+880212345678', 'phone']) {
        expect(internationalPhone(bangladesh, typed), isNull, reason: typed);
      }
    });

    test('other countries keep their own code', () {
      final india = phoneCountries.firstWhere((country) => country.code == '+91');
      expect(internationalPhone(india, '098123 45678'), '+919812345678');
      expect(internationalPhone(bangladesh, '+44 7400 123456'), '+447400123456');
      expect(internationalPhone(india, '12'), isNull);
    });

    test('numbers read with the country code apart', () {
      expect(displayPhone(phone), '+880 1712-345678');
      expect(displayPhone('+919812345678'), '+91 9812345678');
    });

    test('an account without a password must have a phone', () {
      expect(Account.tryParse({'accountId': accountId, 'username': 'a', 'displayName': 'A'})!.hasPassword, isTrue);
      expect(Account.tryParse({'accountId': accountId, 'username': 'a', 'displayName': 'A', 'hasPassword': false}), isNull);
      final byPhone = Account.tryParse({'accountId': accountId, 'username': 'a', 'displayName': 'A', 'hasPassword': false, 'phone': phone})!;
      expect((byPhone.hasPassword, byPhone.phone), (false, phone));
      expect(Account.tryParse({'accountId': accountId, 'username': 'a', 'displayName': 'A', 'phone': 1}), isNull);
    });
  });

  group('API', () {
    test('phone sign-in sends the number, then the code, without a session', () async {
      final server = PhoneServer();
      final api = server.api(() => token);
      expect(await api.startPhone(phone), challenge);
      expect(sent(server.requests.last), {'phone': phone});
      expect(await api.verifyPhone(challenge, '222222'), isNull, reason: 'a new number');
      final session = await api.registerPhone(challenge, 'rider_one', 'Rider One');
      expect(sent(server.requests.last), {'challengeId': challenge, 'username': 'rider_one', 'displayName': 'Rider One'});
      expect((session.token, session.account.hasPassword, session.account.phone), (token, false, phone));
      final again = await api.verifyPhone(challenge, '222222');
      expect(again!.account.accountId, accountId);
      for (final request in server.requests) {
        expect(request.headers.containsKey('Authorization'), isFalse);
      }
    });

    test('an account without a password starts closing with no password, and recovers by phone', () async {
      final server = PhoneServer();
      final api = server.api(() => token);
      expect(await api.startDeactivation(null), challenge);
      expect(sent(server.requests.last), <String, dynamic>{});
      await api.startPhoneRecovery(phone);
      expect(server.requests.last.url.path, '/v1/auth/recovery/challenge');
      expect(sent(server.requests.last), {'phone': phone});
      expect(server.requests.last.headers.containsKey('Authorization'), isFalse);
    });

    test('phone answers outside the contract are refused', () async {
      Future<void> refuses(Object body, Future<Object?> Function(ApiClient api) call) async {
        final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => token, client: MockClient((_) async => json(body)));
        await expectLater(call(api), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.protocol)));
      }

      await refuses({'status': 'newAccount', 'accessToken': token}, (api) => api.verifyPhone(challenge, '222222'));
      await refuses({'status': 'maybe'}, (api) => api.verifyPhone(challenge, '222222'));
      await refuses({'status': 'signedIn', 'accessToken': 'short', 'account': PhoneServer().account}, (api) => api.verifyPhone(challenge, '222222'));
      await refuses({'challengeId': 'nope'}, (api) => api.startPhone(phone));
      await refuses({'accountId': accountId}, (api) => api.confirmPhoneLink(challenge, '222222'));
    });
  });

  group('screens', () {
    Future<AuthController> pumpSignIn(WidgetTester tester, PhoneServer server, {bool lifecycle = false}) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      FlutterSecureStorage.setMockInitialValues({});
      late final AuthController auth;
      auth = AuthController(api: server.api(() => auth.token));
      // Signing in swaps the screen, as the app's own gate does.
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: Builder(builder: (context) =>
        AuthScope.of(context).status == AuthStatus.signedIn ? const Text('Signed in') : SignInScreen(lifecycle: lifecycle)))));
      return auth;
    }

    Future<void> enterCode(WidgetTester tester, String action) async {
      await tester.enterText(find.byType(TextField).last, '222222');
      await tester.tap(find.widgetWithText(FilledButton, action));
      await tester.pumpAndSettle();
    }

    testWidgets('onboarding has three slides that swipe, with page dots (D10)', (tester) async {
      await pumpSignIn(tester, PhoneServer());
      expect(find.text('Ride. Explore.\nBelong.'), findsOneWidget);
      expect(find.bySemanticsLabel('Slide 1 of 3'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Stay together.\nStay safe.'), findsOneWidget);
      expect(find.bySemanticsLabel('Slide 2 of 3'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Talk to\nyour crew.'), findsOneWidget);
      // The buttons stay on every slide.
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      expect(find.text('Get started with your phone'), findsOneWidget);
    });

    testWidgets('a new rider confirms a phone number, then picks a name and username', (tester) async {
      final server = PhoneServer();
      final auth = await pumpSignIn(tester, server);
      await tester.tap(find.text('Get Started'));
      await tester.pumpAndSettle();
      expect(find.text('Get started with your phone'), findsOneWidget);
      expect(find.text('+880'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '0171');
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
      await tester.pump();
      expect(find.text('Enter a Bangladesh mobile number, such as 01712 345678.'), findsOneWidget);
      expect(server.requests, isEmpty);

      await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '01712 345678');
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
      await tester.pumpAndSettle();
      expect(sent(server.requests.single), {'phone': phone});
      expect(find.text('Sent to +880 1712-345678. In development no SMS is sent and the code is 222222.'), findsOneWidget);
      expect(find.text('Resend code in 0:30'), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
      expect(find.text('Resend code in 0:18'), findsOneWidget);
      await tester.pump(const Duration(seconds: 18));
      expect(find.text('Resend code'), findsOneWidget);

      await tester.tap(find.text('Resend code'));
      await tester.pump();
      expect(find.text('A new code is on its way.'), findsOneWidget);
      await enterCode(tester, 'Verify & Continue');
      expect(sent(server.requests.last), {'challengeId': resent, 'code': '222222'}, reason: 'the resent challenge is checked');

      expect(find.text('Finish your account'), findsOneWidget);
      expect(auth.status, isNot(AuthStatus.signedIn));
      await tester.enterText(find.widgetWithText(TextField, 'Your name'), 'Rider One');
      await tester.enterText(find.widgetWithText(TextField, 'Username'), 'taken');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(find.text('That username is taken. Choose another.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Username'), 'rider_one');
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
      expect(sent(server.requests.last), {'challengeId': resent, 'username': 'rider_one', 'displayName': 'Rider One'});
      expect(auth.status, AuthStatus.signedIn);
      expect(auth.account!.phone, phone);
    });

    testWidgets('a known number signs straight in, and username login stays one tap away', (tester) async {
      final server = PhoneServer()..known = true;
      final auth = await pumpSignIn(tester, server);
      await tester.tap(find.textContaining('Already have an account?'));
      await tester.pumpAndSettle();
      expect(find.text('Log in with your phone'), findsOneWidget);
      await tester.tap(find.text('Use username and password instead'));
      await tester.pumpAndSettle();
      expect(find.text('Log in to Groupify'), findsOneWidget);
      await tester.tap(find.text('Use your phone number instead'));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '1712345678');
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
      await tester.pumpAndSettle();
      await enterCode(tester, 'Verify & Continue');
      expect(auth.status, AuthStatus.signedIn);
      expect(find.text('Finish your account'), findsNothing);
    });

    testWidgets('a deactivated account made with a phone is recovered with its number', (tester) async {
      final server = PhoneServer();
      final auth = await pumpSignIn(tester, server, lifecycle: true);
      auth.notice = SignedOutNotice(SignedOutReason.deactivated, DateTime.parse(recoveryUntil).toLocal(), true);
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: const SignInScreen(lifecycle: true,
        key: ValueKey('again')))));
      expect(find.text('Log in with your phone'), findsOneWidget);
      await tester.tap(find.text('Recover a deactivated account'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the phone number of your deactivated account. Recovery works within 30 days of deactivation.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '01712345678');
      await tester.tap(find.widgetWithText(FilledButton, 'Continue recovery'));
      await tester.pumpAndSettle();
      expect(sent(server.requests.last), {'phone': phone});
      await enterCode(tester, 'Restore account');
      expect(find.text('Account restored'), findsOneWidget);
      expect(find.text('Log in with your phone number and a new code.'), findsOneWidget);
      expect(auth.status, isNot(AuthStatus.signedIn));
    });

    testWidgets('closing an account without a password sends the code to its phone', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      FlutterSecureStorage.setMockInitialValues({});
      final server = PhoneServer()..known = true;
      late final AuthController auth;
      auth = AuthController(api: server.api(() => auth.token));
      await tester.runAsync(() => auth.verifyPhone(challenge, '222222'));
      // Signing out swaps the screen, as the app's own gate does.
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: Builder(builder: (context) =>
        AuthScope.of(context).status == AuthStatus.signedIn
            ? const AccountClosureScreen(closure: AccountClosure.deactivate) : const Text('Signed out')))));
      expect(find.widgetWithText(TextField, 'Confirm your password'), findsNothing);
      expect(find.text('To confirm, we will send a code to +880 1712-345678.'), findsOneWidget);
      expect(find.textContaining('with your phone number and a code'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
      await tester.pumpAndSettle();
      expect(sent(server.requests.last), <String, dynamic>{});
      expect(find.textContaining('Enter the code sent to +880 1712-345678.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '222222');
      await tester.tap(find.widgetWithText(FilledButton, 'Deactivate account'));
      await tester.pumpAndSettle();
      expect(auth.status, AuthStatus.signedOut);
      expect(auth.notice!.byPhone, isTrue);
    });

    testWidgets('a username account adds a phone number with a code', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      FlutterSecureStorage.setMockInitialValues({});
      final server = PhoneServer()..hasPassword = true;
      late final AuthController auth;
      auth = AuthController(api: server.api(() => auth.token));
      await tester.runAsync(() => auth.verify(challenge, '222222'));
      expect(auth.account!.phone, isNull);
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: const PhoneNumberScreen())));
      expect(find.text('Add your mobile number to log in with a code instead of your username and password.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Phone number'), '01712345678');
      await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
      await tester.pumpAndSettle();
      expect(server.requests.last.url.path, '/v1/auth/phone/link/challenge');
      expect(server.requests.last.headers['Authorization'], 'Bearer $token');
      await enterCode(tester, 'Verify & Save');
      expect(auth.account!.phone, phone);
      expect(find.text('Phone number saved'), findsOneWidget);
      expect(find.text('+880 1712-345678'), findsOneWidget);
    });
  });
}
