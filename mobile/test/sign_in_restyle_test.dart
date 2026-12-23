import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/sign_in_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/code_cells.dart';
import 'package:groupify/widgets/ride_art.dart';
import 'package:material_ui/material_ui.dart';

import 'account_test.dart' as account;

Future<account.AuthServer> openSignIn(WidgetTester tester, {Size size = const Size(430, 932), bool lifecycle = true}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  FlutterSecureStorage.setMockInitialValues({});
  await tester.pumpWidget(const SizedBox());
  final server = account.AuthServer();
  late final AuthController auth;
  auth = AuthController(api: server.api(() => auth.token));
  await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: SignInScreen(lifecycle: lifecycle))));
  await tester.pumpAndSettle();
  return server;
}

bool road(Widget w) => w is BrandArt && w.asset == 'assets/art/roads/sunrise.svg';

void main() {
  testWidgets('a failed session check says the rider is still signed in, in a card with Try again', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final semantics = tester.ensureSemantics();
    final auth = AuthController(api: account.AuthServer().api(() => null))..status = AuthStatus.unavailable;
    await tester.pumpWidget(GroupifyApp(auth: auth));
    await tester.pump();
    expect(find.text('Unable to check your session.'), findsOneWidget);
    expect(find.text('You are still signed in on this phone. Check your connection and try again.'), findsOneWidget);
    expect(find.bySemanticsLabel('Groupify'), findsOneWidget);
    expect(find.text('Move Together.'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    await tester.pumpAndSettle();
    // With nothing stored the retry ends signed out, on the welcome page.
    expect(auth.status, AuthStatus.signedOut);
    expect(find.text('Ride out together.\nGet home together.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('while the session is checked the splash says so, under the logo and "Move Together."', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(GroupifyApp(auth: AuthController(api: account.AuthServer().api(() => null))));
    expect(find.text('Move Together.'), findsOneWidget);
    expect(find.bySemanticsLabel('Checking your session'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Welcome has one promise as a header, Get Started opens "Join the ride." and Log in opens the log in form',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await openSignIn(tester);
    expect(find.bySemanticsLabel('Ride out together.\nGet home together.'), findsOneWidget);
    expect(tester.getSemantics(find.text('Ride out together.\nGet home together.')), isSemantics(isHeader: true));
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Join the ride.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Your name'), findsOneWidget);
    await tester.tap(find.text('Already have an account? Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Good to have you back.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('each field is labelled above, and a screen reader hears its name once', (tester) async {
    final semantics = tester.ensureSemantics();
    await openSignIn(tester);
    await tester.tap(find.textContaining('Already have an account?'));
    await tester.pumpAndSettle();
    for (final label in ['Username', 'Password']) {
      expect(find.text(label), findsNWidgets(2), reason: 'above the field and inside it');
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(find.text('Recover a deactivated account'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the road sits under the form on a tall phone and gives way on a short one', (tester) async {
    await openSignIn(tester);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate(road), findsOneWidget);

    await openSignIn(tester, size: const Size(320, 568));
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate(road), findsNothing);
  });

  testWidgets('the code sheet draws six boxes over one field, and Close sends nothing', (tester) async {
    final server = await openSignIn(tester);
    await tester.tap(find.textContaining('Already have an account?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'zunayed');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), account.password);
    await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your code'), findsOneWidget);
    expect(find.text('Code for zunayed'), findsOneWidget);
    expect(find.text('In development the code is 222222.'), findsOneWidget);
    expect(find.descendant(of: find.byType(CodeCells), matching: find.byType(TextField)), findsOneWidget);
    expect(tester.getSize(find.byTooltip('Close')).height, greaterThanOrEqualTo(44));
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your code'), findsNothing);
    expect(server.requests.map((r) => r.url.path), isNot(contains('/v1/auth/verify')));
  });

  testWidgets('the code sheet still asks for all six digits, then verifies', (tester) async {
    final server = await openSignIn(tester);
    await tester.tap(find.textContaining('Already have an account?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'zunayed');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), account.password);
    await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
    await tester.pumpAndSettle();
    final code = find.descendant(of: find.byType(CodeCells), matching: find.byType(TextField));
    await tester.enterText(code, '222');
    await tester.tap(find.widgetWithText(FilledButton, 'Verify & Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the 6-digit code.'), findsOneWidget);
    expect(server.requests.map((r) => r.url.path), isNot(contains('/v1/auth/verify')));
    await tester.enterText(code, '222222');
    await tester.tap(find.widgetWithText(FilledButton, 'Verify & Continue'));
    await tester.pumpAndSettle();
    expect(server.requests.last.url.path, '/v1/auth/verify');
  });
}
