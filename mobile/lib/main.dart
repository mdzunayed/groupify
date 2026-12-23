import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'auth/auth_controller.dart';
import 'screens/shell.dart';
import 'screens/sign_in_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  final auth = AuthController()..restore();
  runApp(GroupifyApp(auth: auth));
}

/// Makes the session available to every screen and rebuilds dependents when it changes.
class AuthScope extends InheritedNotifier<AuthController> {
  const AuthScope({super.key, required AuthController auth, required super.child}) : super(notifier: auth);

  static AuthController of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AuthScope>()!.notifier!;
  static AuthController read(BuildContext context) => context.getInheritedWidgetOfExactType<AuthScope>()!.notifier!;
}

class GroupifyApp extends StatelessWidget {
  const GroupifyApp({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AuthScope(auth: auth, child: MaterialApp(
      title: 'Groupify',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const _AuthGate(),
    ));
  }
}

/// The app's trust boundary: sign-in, sign-up and recovery without a session, the tab shell with one.
class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  AuthStatus? _shown;

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    if (_shown == AuthStatus.signedIn && auth.status != AuthStatus.signedIn) {
      // Pages opened above the tabs (a ride, the live ride, account closure, their dialogs) belong to the session that
      // just ended, by sign out, closure or a 401 the server confirmed. Closing them shows sign-in instead of a Retry
      // that can never work.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      });
    }
    _shown = auth.status;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (auth.status) {
        AuthStatus.loading => const _Splash(key: ValueKey('loading')),
        AuthStatus.unavailable => _Splash(key: const ValueKey('unavailable'), message: 'Unable to check your session.', onRetry: auth.restore),
        AuthStatus.signedOut => const SignInScreen(key: ValueKey('signed-out')),
        // A new account or session gets a fresh shell, so no screen keeps another rider's data.
        AuthStatus.signedIn => AppShell(key: ValueKey('shell:${auth.account?.accountId}:${auth.token?.substring(0, 16)}')),
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash({super.key, this.message, this.onRetry});
  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/images/splash-mountains.jpg', fit: BoxFit.cover, alignment: Alignment.bottomCenter),
        SafeArea(child: Padding(padding: const EdgeInsets.all(Space.xl), child: Column(children: [
          const Spacer(),
          Image.asset('assets/images/splash-lockup.png', width: 220, semanticLabel: 'Groupify'),
          const SizedBox(height: Space.sm),
          const Text('Move Together.', style: TextStyle(fontFamily: 'Montserrat', fontStyle: FontStyle.italic, fontSize: 18, color: Colors.white70)),
          const Spacer(),
          if (message != null) ...[
            Text(message!, style: AppText.body.copyWith(color: Colors.white)),
            const SizedBox(height: Space.md),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ] else
            const CircularProgressIndicator(color: Colors.white),
          const SizedBox(height: Space.xxl),
        ]))),
      ]),
    );
  }
}
