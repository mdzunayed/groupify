import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../main.dart';
import '../theme.dart';

/// Development sign-in against the existing backend: username + password, then the test OTP (222222).
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _started = false;
  bool _register = false;
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final auth = AuthScope.read(context);
    if (_username.text.trim().isEmpty || _password.text.isEmpty || (_register && _name.text.trim().isEmpty)) {
      setState(() => _error = 'Fill in every field to continue.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final challenge = _register
          ? await auth.register(_username.text.trim(), _name.text.trim(), _password.text)
          : await auth.login(_username.text.trim(), _password.text);
      if (!mounted) return;
      setState(() => _busy = false);
      await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true,
        backgroundColor: AppColors.surface, builder: (_) => _OtpSheet(challengeId: challenge, sentTo: _username.text.trim()));
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.kind) {
          ApiFailure.authentication => 'Username or password is incorrect.',
          ApiFailure.conflict => 'That username is taken. Choose another.',
          ApiFailure.invalid => 'Check the name, username and password and try again.',
          _ => error.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) return _Welcome(onStart: (register) => setState(() { _started = true; _register = register; }));
    return Scaffold(
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: ListView(
        padding: const EdgeInsets.all(Space.xl),
        children: [
          Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back),
            onPressed: () => setState(() { _started = false; _error = null; }))),
          const SizedBox(height: Space.lg),
          Center(child: Image.asset('assets/images/mark-on-light.png', height: 64, semanticLabel: 'Groupify')),
          const SizedBox(height: Space.xl),
          Semantics(header: true, child: Text(_register ? 'Create your account' : 'Log in to Groupify', style: AppText.display.copyWith(fontSize: 28))),
          const SizedBox(height: Space.sm),
          Text(_register ? 'Pick a username and password. We will confirm with a code.' : 'Enter your username and password. We will confirm with a code.',
            style: AppText.muted),
          const SizedBox(height: Space.xl),
          if (_register) ...[
            TextField(controller: _name, enabled: !_busy, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Your name')),
            const SizedBox(height: Space.md),
          ],
          TextField(controller: _username, enabled: !_busy, autocorrect: false, decoration: const InputDecoration(labelText: 'Username'),
            autofillHints: const [AutofillHints.username]),
          const SizedBox(height: Space.md),
          TextField(controller: _password, enabled: !_busy, obscureText: true, decoration: const InputDecoration(labelText: 'Password'),
            autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password], onSubmitted: (_) => _submit()),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.md),
            child: Semantics(liveRegion: true, child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
          const SizedBox(height: Space.xl),
          FilledButton(onPressed: _busy ? null : _submit, child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : const Text('Send OTP')),
          const SizedBox(height: Space.md),
          TextButton(onPressed: _busy ? null : () => setState(() { _register = !_register; _error = null; }),
            child: Text(_register ? 'Already have an account? Log in' : 'New to Groupify? Create an account')),
        ],
      )))),
    );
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
          colors: [Colors.transparent, Color(0xE60B0B0D), AppColors.ink], stops: [0.35, 0.62, 1]))),
        SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Spacer(),
            Semantics(header: true, child: const Text('Ride. Explore.\nBelong.', style: TextStyle(fontFamily: 'Montserrat', fontSize: 36,
              height: 1.15, fontWeight: FontWeight.w800, color: Colors.white))),
            const SizedBox(height: Space.md),
            const Text('Plan rides with your group, stay connected on the road and keep everyone safe.',
              style: TextStyle(fontFamily: 'Montserrat', fontSize: 16, height: 1.5, color: Color(0xFFC4C8CF))),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: () => onStart(true), child: const Row(mainAxisAlignment: MainAxisAlignment.center,
              children: [Text('Get Started'), SizedBox(width: Space.sm), Icon(Icons.arrow_forward, size: 20)])),
            const SizedBox(height: Space.md),
            Center(child: TextButton(onPressed: () => onStart(false),
              child: const Text.rich(TextSpan(text: 'Already have an account? ', style: TextStyle(color: Color(0xFFC4C8CF), fontWeight: FontWeight.w500),
                children: [TextSpan(text: 'Log in', style: TextStyle(color: Color(0xFF7EA2FF), fontWeight: FontWeight.w700))])))),
          ]),
        )))),
      ]),
    );
  }
}

class _OtpSheet extends StatefulWidget {
  const _OtpSheet({required this.challengeId, required this.sentTo});
  final String challengeId;
  final String sentTo;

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
    final auth = AuthScope.read(context);
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _error = null; });
    try {
      await auth.verify(widget.challengeId, _code.text);
      navigator.pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.kind == ApiFailure.authentication ? 'That code is not right or has expired.' : error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: const Text('Enter OTP', style: AppText.section)),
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
            : const Text('Verify & Continue')),
      ]),
    );
  }
}
