import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../auth/auth_controller.dart';
import '../config.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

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
        await _askCode(_OtpSheet(title: 'Enter OTP', sentTo: username, action: 'Verify & Continue',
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

  Future<bool?> _askCode(_OtpSheet sheet) => showModalBottomSheet<bool>(context: context, isScrollControlled: true,
    showDragHandle: true, backgroundColor: AppColors.surface, builder: (_) => sheet);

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
    final (title, subtitle) = switch (_mode) {
      _Mode.register => ('Create your account', 'Pick a username and password. We will confirm with a code.'),
      _Mode.login => ('Log in to Groupify', 'Enter your username and password. We will confirm with a code.'),
      _Mode.recover => ('Recover your account',
        'Enter the username and password of your deactivated account. Recovery works within 30 days of deactivation.'),
    };
    return Scaffold(
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: ListView(
        padding: const EdgeInsets.all(Space.xl),
        children: [
          Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back),
            onPressed: _busy ? null : () => _mode == _Mode.recover ? _switch(_Mode.login) : _back(auth))),
          const SizedBox(height: Space.lg),
          Center(child: Image.asset('assets/images/mark-on-light.png', height: 64, semanticLabel: 'Groupify')),
          const SizedBox(height: Space.xl),
          Semantics(header: true, child: Text(title, style: AppText.display.copyWith(fontSize: 28))),
          const SizedBox(height: Space.sm),
          Text(subtitle, style: AppText.muted),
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
            TextField(controller: _name, enabled: !_busy, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Your name')),
            const SizedBox(height: Space.md),
          ],
          TextField(controller: _username, enabled: !_busy, autocorrect: false, decoration: const InputDecoration(labelText: 'Username'),
            autofillHints: const [AutofillHints.username]),
          const SizedBox(height: Space.md),
          TextField(controller: _password, enabled: !_busy, obscureText: true, decoration: const InputDecoration(labelText: 'Password'),
            autofillHints: [_mode == _Mode.register ? AutofillHints.newPassword : AutofillHints.password], onSubmitted: (_) => _submit()),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.md),
            child: Semantics(liveRegion: true, child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
          const SizedBox(height: Space.xl),
          FilledButton(onPressed: _busy ? null : _submit, child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Text(_mode == _Mode.recover ? 'Continue recovery' : 'Send OTP')),
          const SizedBox(height: Space.md),
          TextButton(onPressed: _busy ? null : () => _switch(_mode == _Mode.login ? _Mode.register : _Mode.login),
            child: Text(switch (_mode) {
              _Mode.register => 'Already have an account? Log in',
              _Mode.login => 'New to Groupify? Create an account',
              _Mode.recover => 'Back to log in',
            })),
          if (widget.lifecycle && _mode == _Mode.login)
            TextButton(onPressed: _busy ? null : () => _switch(_Mode.recover), child: const Text('Recover a deactivated account')),
        ],
      )))),
    );
  }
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

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onStart});
  final ValueChanged<bool> onStart;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/images/onboarding-ride.jpg', fit: BoxFit.cover, alignment: Alignment.topCenter),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [Colors.transparent, AppColors.nightGlass, AppColors.ink], stops: [0.35, 0.62, 1]))),
        SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Spacer(),
            Semantics(header: true, child: const Text('Ride. Explore.\nBelong.', style: TextStyle(fontFamily: 'Montserrat', fontSize: 36,
              height: 1.15, fontWeight: FontWeight.w800, color: Colors.white))),
            const SizedBox(height: Space.md),
            const Text('Plan rides with your group, stay connected on the road and keep everyone safe.',
              style: TextStyle(fontFamily: 'Montserrat', fontSize: 16, height: 1.5, color: AppColors.nightMuted)),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: () => onStart(true), child: const Row(mainAxisAlignment: MainAxisAlignment.center,
              children: [Text('Get Started'), SizedBox(width: Space.sm), Icon(Icons.arrow_forward, size: 20)])),
            const SizedBox(height: Space.md),
            Center(child: TextButton(onPressed: () => onStart(false),
              child: const Text.rich(TextSpan(text: 'Already have an account? ', style: TextStyle(color: AppColors.nightMuted, fontWeight: FontWeight.w500),
                children: [TextSpan(text: 'Log in', style: TextStyle(color: AppColors.nightBrandText, fontWeight: FontWeight.w700))])))),
          ]),
        )))),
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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(widget.title, style: AppText.section)),
        const SizedBox(height: Space.xs),
        Text('Code for ${widget.sentTo}. In development the code is 222222.', style: AppText.muted),
        const SizedBox(height: Space.xl),
        TextField(controller: _code, autofocus: true, enabled: !_busy, keyboardType: TextInputType.number, maxLength: 6,
          textAlign: TextAlign.center, autofillHints: const [AutofillHints.oneTimeCode],
          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 28, letterSpacing: 16, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(counterText: '', hintText: '······'), onSubmitted: (_) => _verify()),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
          child: Semantics(liveRegion: true, child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
        const SizedBox(height: Space.xl),
        FilledButton(onPressed: _busy ? null : _verify, child: _busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
            : Text(widget.action)),
      ]),
    );
  }
}
