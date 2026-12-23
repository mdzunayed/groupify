import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'auth/auth_controller.dart';
import 'screens/shell.dart';
import 'screens/sign_in_screen.dart';
import 'theme.dart';
import 'widgets/ride_art.dart';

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
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      // Status bar icons follow the theme; screens with art behind the status bar set their own.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: child!),
      home: const _AuthGate(),
    ));
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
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

/// Design pages 3 and 4: the night road under the logo while the session is checked, and a card at the bottom when it
/// could not be.
class _Splash extends StatelessWidget {
  const _Splash({super.key, this.message, this.onRetry});
  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.night,
      body: Stack(fit: StackFit.expand, children: [
        const BrandArt('assets/art/brand/splash.svg', alignment: Alignment.bottomCenter),
        // A short screen or large text scrolls rather than cutting the card off.
        SafeArea(child: LayoutBuilder(builder: (context, box) => SingleChildScrollView(child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight), child: IntrinsicHeight(child: Padding(
          padding: const EdgeInsets.all(Space.lgPlus), child: Column(children: [
          const Spacer(),
          const BrandArt('assets/art/brand/logo-on-dark.svg', width: 112, fit: BoxFit.contain, semanticLabel: 'Groupify'),
          const SizedBox(height: Space.md),
          const ExcludeSemantics(child: Text('Groupify', style: TextStyle(fontFamily: 'Montserrat', fontSize: 38,
            fontWeight: FontWeight.w800, color: Colors.white))),
          if (message == null) ...[
            const SizedBox(height: Space.sm),
            const Text('Move Together.', style: TextStyle(fontFamily: 'Montserrat', fontStyle: FontStyle.italic, fontSize: 18,
              fontWeight: FontWeight.w700, color: Colors.white)),
          ],
          const Spacer(flex: 2),
          if (message != null)
            Semantics(container: true, liveRegion: true, child: Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(color: AppColors.nightCard, borderRadius: BorderRadius.circular(Radii.card),
                border: Border.all(color: AppColors.nightBorder)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.wifi_off, size: 22, color: AppColors.nightNoticeText),
                  const SizedBox(width: Space.md),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(message!, style: AppText.title.copyWith(color: Colors.white)),
                    const SizedBox(height: 2),
                    Text('You are still signed in on this phone. Check your connection and try again.',
                      style: context.type.muted.copyWith(color: AppColors.nightMuted)),
                  ])),
                ]),
                const SizedBox(height: Space.lg),
                FilledButton(onPressed: onRetry, child: const Text('Try again')),
              ]),
            ))
          else
            Semantics(label: 'Checking your session', child: const CircularProgressIndicator(color: Colors.white)),
          const SizedBox(height: Space.lg),
        ]))))))),
      ]),
    );
  }
}
