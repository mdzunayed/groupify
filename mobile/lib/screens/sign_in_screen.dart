import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../auth/auth_controller.dart';
import '../config.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/code_cells.dart';
import '../widgets/common.dart';
import '../widgets/ride_art.dart';

/// Development sign-in against the existing backend: username + password, then the test OTP (222222). On development
/// servers it also recovers a deactivated account.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.lifecycle = accountLifecycle});

  /// Whether to offer "Recover a deactivated account".
  final bool lifecycle;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

enum _Mode { register, login, recover }

class _SignInScreenState extends State<SignInScreen> {
  bool _started = false;
  _Mode _mode = _Mode.login;
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _restored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Right after deactivation or a deletion request the log in form opens, with the recovery deadline on top.
    if (AuthScope.of(context).notice != null) _started = true;
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _switch(_Mode mode) => setState(() { _mode = mode; _error = null; _restored = false; });

  Future<void> _submit() async {
    final auth = AuthScope.read(context);
    final mode = _mode;
    final username = _username.text.trim();
    if (username.isEmpty || _password.text.isEmpty || (mode == _Mode.register && _name.text.trim().isEmpty)) {
      setState(() => _error = 'Fill in every field to continue.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final challenge = switch (mode) {
        _Mode.register => await auth.register(username, _name.text.trim(), _password.text),
        _Mode.login => await auth.login(username, _password.text),
        _Mode.recover => await auth.startRecovery(username, _password.text),
      };
      if (!mounted) return;
      setState(() => _busy = false);
      if (mode == _Mode.recover) {
        final restored = await _askCode(_OtpSheet(title: 'Confirm recovery', sentTo: username, action: 'Restore account',
          submit: (code) => auth.confirmRecovery(challenge, code), describe: _recoveryFailure));
        // Recovery issues no session, so the rider logs in again with a fresh code.
        if (restored == true && mounted) {
          _password.clear();
          auth.dismissNotice();
          setState(() { _mode = _Mode.login; _restored = true; });
        }
      } else {
        await _askCode(_OtpSheet(title: 'Enter your code', sentTo: username, action: 'Verify & Continue',
          submit: (code) => auth.verify(challenge, code)));
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch ((mode, error.kind)) {
          (_Mode.recover, ApiFailure.authentication) => 'Recovery could not start. Check your username and password. '
              'It works only for a deactivated account, within 30 days of deactivation.',
          (_Mode.recover, ApiFailure.unavailable) => 'Recovery is not available on this server right now.',
          (_, ApiFailure.authentication) => widget.lifecycle
              ? 'Username or password is incorrect. If you deactivated this account, recover it below.'
              : 'Username or password is incorrect.',
          (_, ApiFailure.conflict) => 'That username is taken. Choose another.',
          (_Mode.register, ApiFailure.invalid) => 'Check the name, username and password and try again.',
          (_, ApiFailure.invalid) => 'Check the username and password and try again.',
          _ => error.message,
        };
      });
    }
  }

  Future<bool?> _askCode(_OtpSheet sheet) => showModalBottomSheet<bool>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true,
    showDragHandle: true, backgroundColor: context.colors.surface, builder: (_) => sheet);

  static String _recoveryFailure(ApiException error) => switch (error.kind) {
    ApiFailure.authentication => 'That code is not right or has expired.',
    ApiFailure.conflict => 'This account can no longer be recovered. The 30 days may have passed.',
    ApiFailure.unavailable => 'Recovery is not available on this server right now.',
    _ => error.message,
  };

  void _back(AuthController auth) {
    auth.dismissNotice();
    setState(() { _started = false; _error = null; _restored = false; });
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final notice = auth.notice;
    if (!_started) {
      return _Welcome(onStart: (register) => setState(() { _started = true; _mode = register ? _Mode.register : _Mode.login; }));
    }
    // Design pages 6 to 8. The PDF asks for a phone number; this app signs in with a username and password, so the
    // fields and the subtitles say that instead.
    final (title, subtitle) = switch (_mode) {
      _Mode.register => ('Join the ride.', 'Pick a username and password. We will confirm with a 6-digit code.'),
      _Mode.login => ('Good to have you back.', 'Enter your username and password. We will confirm with a 6-digit code.'),
      _Mode.recover => ('Pick up where you left off.',
        'Enter the username and password of your deactivated account. Recovery works within 30 days of deactivation.'),
    };
    final media = MediaQuery.of(context);
    return Scaffold(body: LayoutBuilder(builder: (context, box) {
      // The road at the bottom is decoration: it gives way to the keyboard, short screens, large text and notices.
      final road = media.viewInsets.bottom == 0 && box.maxHeight >= 700 && media.textScaler.scale(1) <= 1.3 && notice == null &&
          !_restored;
      return Column(children: [
        Expanded(child: SafeArea(bottom: !road, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.sm, Space.lgPlus, Space.xl),
            children: [
              Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back),
                onPressed: _busy ? null : () => _mode == _Mode.recover ? _switch(_Mode.login) : _back(auth))),
              const SizedBox(height: Space.md),
              // The ink logo disappears on the dark sheet (page 61), so dark takes the logo drawn for dark grounds.
              Align(alignment: Alignment.centerLeft, child: BrandArt(
                Theme.of(context).brightness == Brightness.dark ? 'assets/art/brand/logo-on-dark.svg' : 'assets/art/brand/logo-on-light.svg',
                width: 48, fit: BoxFit.contain, semanticLabel: 'Groupify')),
              const SizedBox(height: Space.lg),
              Semantics(header: true, child: Text(title, style: AppText.display)),
              const SizedBox(height: Space.sm),
              Text(subtitle, style: context.type.muted),
              if (notice != null) ...[
                const SizedBox(height: Space.lg),
                _Notice(notice: notice, lifecycle: widget.lifecycle),
              ],
              if (_restored) ...[
                const SizedBox(height: Space.lg),
                const InlineState(icon: Icons.check_circle_outline, title: 'Account restored',
                  message: 'Log in with your password and a new code.'),
              ],
              const SizedBox(height: Space.xl),
              if (_mode == _Mode.register) ...[
                _Field(label: 'Your name', child: TextField(controller: _name, enabled: !_busy, textCapitalization: TextCapitalization.words,
                  decoration: _Field.decoration('Your name'))),
                const SizedBox(height: Space.lg),
              ],
              _Field(label: 'Username', child: TextField(controller: _username, enabled: !_busy, autocorrect: false,
                decoration: _Field.decoration('Username'), autofillHints: const [AutofillHints.username])),
              const SizedBox(height: Space.lg),
              _Field(label: 'Password', child: TextField(controller: _password, enabled: !_busy, obscureText: true,
                decoration: _Field.decoration('Password'),
                autofillHints: [_mode == _Mode.register ? AutofillHints.newPassword : AutofillHints.password], onSubmitted: (_) => _submit())),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.md),
                child: Semantics(liveRegion: true, child: Text(_error!, style: context.type.muted.copyWith(color: context.colors.dangerText)))),
              const SizedBox(height: Space.xl),
              FilledButton(onPressed: _busy ? null : _submit, child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Text(_mode == _Mode.recover ? 'Continue recovery' : 'Send OTP')),
              const SizedBox(height: Space.md),
              if (widget.lifecycle && _mode == _Mode.login)
                TextButton(onPressed: _busy ? null : () => _switch(_Mode.recover),
                  style: TextButton.styleFrom(foregroundColor: context.colors.textMuted), child: const Text('Recover a deactivated account')),
              TextButton(onPressed: _busy ? null : () => _switch(_mode == _Mode.login ? _Mode.register : _Mode.login),
                style: TextButton.styleFrom(foregroundColor: context.colors.brandText),
                child: Text(switch (_mode) {
                  _Mode.register => 'Already have an account? Log in',
                  _Mode.login => 'New to Groupify? Create an account',
                  _Mode.recover => 'Back to log in',
                })),
            ],
          ))))),
        if (road) const SizedBox(height: 150, width: double.infinity,
          child: BrandArt('assets/art/roads/sunrise.svg', alignment: Alignment(0, 0.6))),
      ]);
    }));
  }
}

/// A sign-in field with its label above, as pages 6 to 8 draw it. The field keeps the same words as its own label, shown
/// inside while it is empty, so screen readers and autofill still name it; the label above is not read twice.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child});
  final String label;
  final Widget child;

  static InputDecoration decoration(String label) =>
      InputDecoration(labelText: label, floatingLabelBehavior: FloatingLabelBehavior.never);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    ExcludeSemantics(child: Text(label, style: AppText.label)),
    const SizedBox(height: Space.sm),
    child,
  ]);
}

/// What happened to the account that was just signed out, with the server's recovery deadline.
class _Notice extends StatelessWidget {
  const _Notice({required this.notice, required this.lifecycle});
  final SignedOutNotice notice;
  final bool lifecycle;

  @override
  Widget build(BuildContext context) {
    final until = notice.recoveryUntil == null ? null : fullDateTime(notice.recoveryUntil!);
    final recover = lifecycle ? ' with "Recover a deactivated account"' : '';
    final (icon, title, message) = switch (notice.reason) {
      SignedOutReason.deactivated => (Icons.pause_circle_outline, 'Account deactivated',
        'You are signed out on every device and your data is kept. You can recover your account until $until$recover.'),
      SignedOutReason.deletionRequested => (Icons.delete_outline, 'Deletion requested',
        'You are signed out on every device. Your personal data will be deleted after $until. Until then you can still '
            'recover your account$recover.'),
      SignedOutReason.sessionEnded => (Icons.logout, 'Signed out',
        'Your session ended. If you just deactivated your account, you can recover it within 30 days$recover.'),
    };
    return InlineState(icon: icon, title: title, message: message);
  }
}

/// Design page 5: one promise and one main button, with log in below it.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.onStart});
  final ValueChanged<bool> onStart;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // With large text or a short screen the words can reach the bright sky, so the whole picture is dimmed to keep white
    // text at 4.5:1 or more.
    final dim = media.textScaler.scale(1) > 1.3 || media.size.height < 700;
    return Scaffold(
      backgroundColor: AppColors.night,
      body: Stack(fit: StackFit.expand, children: [
        const BrandArt('assets/art/brand/welcome.svg', alignment: Alignment.topCenter),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.transparent, AppColors.nightGlass, AppColors.night], stops: [0.4, 0.62, 0.8]))),
        if (dim) ColoredBox(color: AppColors.night.withValues(alpha: 0.6)),
        // On a short screen or with large text the page scrolls; otherwise the promise sits low over the road.
        SafeArea(child: LayoutBuilder(builder: (context, box) => SingleChildScrollView(child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight), child: IntrinsicHeight(child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480), child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.lg, Space.lgPlus, Space.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Row(children: [
              BrandArt('assets/art/brand/logo-on-dark.svg', width: 40, fit: BoxFit.contain),
              SizedBox(width: Space.sm),
              Flexible(child: Text('Groupify', maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'Montserrat', fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white))),
            ]),
            const Spacer(),
            Semantics(header: true, child: Text('Ride out together.\nGet home together.',
              style: AppText.display.copyWith(color: Colors.white, height: 1.05))),
            const SizedBox(height: Space.md),
            const Text('Plan the ride, hold the formation and look out for each other.',
              style: TextStyle(fontFamily: 'Montserrat', fontSize: 15, height: 1.45, fontWeight: FontWeight.w500, color: Colors.white)),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: () => onStart(true), child: const Row(mainAxisAlignment: MainAxisAlignment.center,
              children: [Flexible(child: Text('Get Started')), SizedBox(width: Space.sm), Icon(Icons.arrow_forward, size: 20)])),
            const SizedBox(height: Space.sm),
            TextButton(onPressed: () => onStart(false),
              child: const Text.rich(TextSpan(text: 'Already have an account? ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                children: [TextSpan(text: 'Log in', style: TextStyle(color: AppColors.nightBrandText, fontWeight: FontWeight.w700))]),
                textAlign: TextAlign.center)),
          ]),
        )))))))),
      ]),
    );
  }
}

class _OtpSheet extends StatefulWidget {
  const _OtpSheet({required this.title, required this.sentTo, required this.action, required this.submit, this.describe});
  final String title;
  final String sentTo;
  final String action;

  /// Sends the code. The sheet closes with true once it succeeds.
  final Future<void> Function(String code) submit;

  /// Explains a refusal; by default a 401 means a wrong or expired code.
  final String Function(ApiException error)? describe;

  @override
  State<_OtpSheet> createState() => _OtpSheetState();
}

class _OtpSheetState extends State<_OtpSheet> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _error = null; });
    try {
      await widget.submit(_code.text);
      navigator.pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = widget.describe?.call(error) ??
            (error.kind == ApiFailure.authentication ? 'That code is not right or has expired.' : error.message);
      });
    }
  }

  /// Design page 9.
  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(child: Padding(
      padding: EdgeInsets.fromLTRB(Space.lgPlus, 0, Space.lgPlus, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Semantics(header: true, child: Text(widget.title, style: AppText.section.copyWith(fontSize: 28)))),
          IconButton(tooltip: 'Close', onPressed: _busy ? null : () => Navigator.of(context).pop(),
            style: IconButton.styleFrom(backgroundColor: context.colors.surfaceMuted, minimumSize: const Size(44, 44)),
            icon: Icon(Icons.close, color: context.colors.text)),
        ]),
        const SizedBox(height: Space.xs),
        Text('Code for ${widget.sentTo}', style: context.type.muted),
        const SizedBox(height: Space.lg),
        CodeCells(controller: _code, autofocus: true, enabled: !_busy, label: 'Enter the 6-digit code', onSubmitted: (_) => _verify()),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
          child: Semantics(liveRegion: true, child: Text(_error!, style: context.type.muted.copyWith(color: context.colors.dangerText)))),
        const SizedBox(height: Space.md),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
          decoration: BoxDecoration(color: context.colors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.field)),
          child: Row(children: [
            Icon(Icons.info_outline, size: 20, color: context.colors.text),
            SizedBox(width: Space.md),
            Expanded(child: Text('In development the code is 222222.', style: context.type.caption)),
          ])),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _busy ? null : _verify, child: _busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
            : Text(widget.action)),
      ]),
    ));
  }
}
