import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../auth/auth_controller.dart';
import '../auth/phone.dart';
import '../config.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/otp_sheet.dart';
import '../widgets/phone_field.dart';

/// Development sign-in against the existing backend. Riders lead with a phone number and a code (design 03); a new
/// number then picks a name and username. Username + password stays available, and so does recovery of a deactivated
/// account on development servers. No SMS provider is approved yet (OD-04), so every code is the test OTP 222222.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.lifecycle = accountLifecycle});

  /// Whether to offer "Recover a deactivated account".
  final bool lifecycle;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

enum _Mode { phone, finish, register, login, recover }

class _SignInScreenState extends State<SignInScreen> {
  bool _started = false;
  _Mode _mode = _Mode.phone;
  bool _newRider = false;
  bool _recoverByPhone = true;
  PhoneCountry _country = phoneCountries.first;
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();

  /// The phone challenge in use: renewed by a resend, then kept for a new number's name and username.
  String? _phoneChallenge;
  bool _busy = false;
  String? _error;
  bool _restored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Right after deactivation or a deletion request the log in form opens, with the recovery deadline on top: the phone
    // form for an account without a password, otherwise username and password.
    final notice = AuthScope.of(context).notice;
    if (notice != null && !_started) {
      _started = true;
      _mode = notice.byPhone ? _Mode.phone : _Mode.login;
      _recoverByPhone = notice.byPhone;
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _switch(_Mode mode) => setState(() {
    if (mode == _Mode.recover) _recoverByPhone = _mode == _Mode.phone;
    _mode = mode;
    _error = null;
    _restored = false;
  });

  void _show(String message) => setState(() { _busy = false; _error = message; });

  String? _typedPhone() {
    final phone = internationalPhone(_country, _phone.text);
    if (phone == null) {
      _show(_phone.text.trim().isEmpty ? 'Enter your phone number.' : _country.code == '+880'
          ? 'Enter a Bangladesh mobile number, such as 01712 345678.'
          : 'Check the phone number. Include the area or mobile code.');
    }
    return phone;
  }

  Future<void> _submit() async {
    switch (_mode) {
      case _Mode.phone:
        return _sendPhoneCode();
      case _Mode.finish:
        return _finish();
      case _Mode.recover when _recoverByPhone:
        return _recoverWithPhone();
      case _Mode.register || _Mode.login || _Mode.recover:
        return _submitPassword();
    }
  }

  Future<void> _sendPhoneCode() async {
    final auth = AuthScope.read(context);
    final phone = _typedPhone();
    if (phone == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      _phoneChallenge = await auth.startPhone(phone);
      if (!mounted) return;
      setState(() => _busy = false);
      var newNumber = false;
      final verified = await showOtpSheet(context, OtpSheet(title: 'Enter OTP', note: phoneCodeNote(displayPhone(phone)),
        action: 'Verify & Continue',
        submit: (code) async { newNumber = !await auth.verifyPhone(_phoneChallenge!, code); },
        resend: () async { _phoneChallenge = await auth.startPhone(phone); },
        describe: (error) => switch (error.kind) {
          ApiFailure.authentication => 'That code is not right or has expired.',
          ApiFailure.conflict => widget.lifecycle
              ? 'This number belongs to a deactivated account. Close this and choose "Recover a deactivated account".'
              : 'This number belongs to a deactivated account.',
          ApiFailure.rateLimited => 'Too many attempts. Wait a few minutes and try again.',
          _ => error.message,
        }));
      // A signed-in rider leaves this screen on its own; a new number goes on to pick a name and username.
      if (verified == true && newNumber && mounted) setState(() { _mode = _Mode.finish; _error = null; });
    } on ApiException catch (error) {
      if (!mounted) return;
      _show(switch (error.kind) {
        ApiFailure.invalid => 'Check the phone number and try again.',
        ApiFailure.rateLimited => 'A code was sent to this number moments ago. Wait 30 seconds, or a few minutes after several tries.',
        ApiFailure.unavailable => 'Phone sign-in is not available on this server right now.',
        _ => error.message,
      });
    }
  }

  Future<void> _finish() async {
    final auth = AuthScope.read(context);
    final username = _username.text.trim(), name = _name.text.trim();
    if (username.isEmpty || name.isEmpty) return _show('Fill in every field to continue.');
    setState(() { _busy = true; _error = null; });
    try {
      await auth.registerPhone(_phoneChallenge!, username, name);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.kind == ApiFailure.authentication) {
        // The verified number is kept for 15 minutes; after that the rider confirms it again.
        setState(() { _mode = _Mode.phone; _phoneChallenge = null; });
        return _show('That took too long. Send a new code to your number.');
      }
      _show(switch (error.kind) {
        ApiFailure.conflict => 'That username is taken. Choose another.',
        ApiFailure.invalid => 'Names have 1 to 80 characters. Usernames have 3 to 32 letters, numbers or underscores and start with a letter.',
        _ => error.message,
      });
    }
  }

  Future<void> _recoverWithPhone() async {
    final auth = AuthScope.read(context);
    final phone = _typedPhone();
    if (phone == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      var challenge = await auth.startPhoneRecovery(phone);
      if (!mounted) return;
      setState(() => _busy = false);
      final restored = await showOtpSheet(context, OtpSheet(title: 'Confirm recovery', note: phoneCodeNote(displayPhone(phone)),
        action: 'Restore account', submit: (code) => auth.confirmRecovery(challenge, code),
        resend: () async { challenge = await auth.startPhoneRecovery(phone); }, describe: _recoveryFailure));
      if (restored == true && mounted) _restoredAccount(_Mode.phone);
    } on ApiException catch (error) {
      if (!mounted) return;
      _show(switch (error.kind) {
        ApiFailure.invalid => 'Check the phone number and try again.',
        ApiFailure.rateLimited => 'Too many codes for this number. Wait a few minutes and try again.',
        ApiFailure.unavailable => 'Recovery is not available on this server right now.',
        _ => error.message,
      });
    }
  }

  Future<void> _submitPassword() async {
    final auth = AuthScope.read(context);
    final mode = _mode;
    final username = _username.text.trim();
    if (username.isEmpty || _password.text.isEmpty || (mode == _Mode.register && _name.text.trim().isEmpty)) {
      return _show('Fill in every field to continue.');
    }
    setState(() { _busy = true; _error = null; });
    try {
      final challenge = switch (mode) {
        _Mode.register => await auth.register(username, _name.text.trim(), _password.text),
        _Mode.recover => await auth.startRecovery(username, _password.text),
        _ => await auth.login(username, _password.text),
      };
      if (!mounted) return;
      setState(() => _busy = false);
      if (mode == _Mode.recover) {
        final restored = await showOtpSheet(context, OtpSheet(title: 'Confirm recovery', note: _testNote(username),
          action: 'Restore account', submit: (code) => auth.confirmRecovery(challenge, code), describe: _recoveryFailure));
        if (restored == true && mounted) _restoredAccount(_Mode.login);
      } else {
        await showOtpSheet(context, OtpSheet(title: 'Enter OTP', note: _testNote(username), action: 'Verify & Continue',
          submit: (code) => auth.verify(challenge, code)));
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      _show(switch ((mode, error.kind)) {
        (_Mode.recover, ApiFailure.authentication) => 'Recovery could not start. Check your username and password. '
            'It works only for a deactivated account, within 30 days of deactivation.',
        (_Mode.recover, ApiFailure.unavailable) => 'Recovery is not available on this server right now.',
        (_, ApiFailure.authentication) => widget.lifecycle
            ? 'Username or password is incorrect. If you deactivated this account, recover it below.'
            : 'Username or password is incorrect. If you signed up with your phone, use your phone number instead.',
        (_, ApiFailure.conflict) => 'That username is taken. Choose another.',
        (_Mode.register, ApiFailure.invalid) => 'Check the name, username and password and try again.',
        (_, ApiFailure.invalid) => 'Check the username and password and try again.',
        _ => error.message,
      });
    }
  }

  static String _testNote(String username) => 'Code for $username. In development the code is 222222.';

  /// Recovery issues no session, so the rider logs in again with a fresh code.
  void _restoredAccount(_Mode next) {
    _password.clear();
    AuthScope.read(context).dismissNotice();
    setState(() { _mode = next; _restored = true; });
  }

  static String _recoveryFailure(ApiException error) => switch (error.kind) {
    ApiFailure.authentication => 'That code is not right or has expired.',
    ApiFailure.conflict => 'This account can no longer be recovered. The 30 days may have passed.',
    ApiFailure.unavailable => 'Recovery is not available on this server right now.',
    _ => error.message,
  };

  void _back(AuthController auth) {
    switch (_mode) {
      case _Mode.recover:
        return _switch(_recoverByPhone ? _Mode.phone : _Mode.login);
      case _Mode.finish:
        return setState(() { _mode = _Mode.phone; _phoneChallenge = null; _error = null; });
      case _Mode.phone || _Mode.login || _Mode.register:
        auth.dismissNotice();
        setState(() { _started = false; _error = null; _restored = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final notice = auth.notice;
    if (!_started) {
      return _Welcome(onStart: (register) => setState(() { _started = true; _newRider = register; _mode = _Mode.phone; }));
    }
    final (title, subtitle) = switch (_mode) {
      _Mode.phone => (_newRider ? 'Get started with your phone' : 'Log in with your phone',
        'Enter your mobile number. We will confirm it with a 6-digit code.'),
      _Mode.finish => ('Finish your account', 'Your number is confirmed. Tell riders who you are and pick a username.'),
      _Mode.register => ('Create your account', 'Pick a username and password. We will confirm with a code.'),
      _Mode.login => ('Log in to Groupify', 'Enter your username and password. We will confirm with a code.'),
      _Mode.recover => ('Recover your account', _recoverByPhone
          ? 'Enter the phone number of your deactivated account. Recovery works within 30 days of deactivation.'
          : 'Enter the username and password of your deactivated account. Recovery works within 30 days of deactivation.'),
    };
    final phoneForm = _mode == _Mode.phone || (_mode == _Mode.recover && _recoverByPhone);
    return Scaffold(
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: ListView(
        padding: const EdgeInsets.all(Space.xl),
        children: [
          Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back),
            onPressed: _busy ? null : () => _back(auth))),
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
            InlineState(icon: Icons.check_circle_outline, title: 'Account restored',
              message: _mode == _Mode.phone ? 'Log in with your phone number and a new code.' : 'Log in with your password and a new code.'),
          ],
          const SizedBox(height: Space.xl),
          if (phoneForm)
            PhoneField(country: _country, onCountry: (value) => setState(() => _country = value), controller: _phone,
              enabled: !_busy, onSubmitted: (_) => _submit())
          else ...[
            if (_mode == _Mode.register || _mode == _Mode.finish) ...[
              TextField(controller: _name, enabled: !_busy, textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name], decoration: const InputDecoration(labelText: 'Your name')),
              const SizedBox(height: Space.md),
            ],
            TextField(controller: _username, enabled: !_busy, autocorrect: false, decoration: InputDecoration(labelText: 'Username',
              helperText: _mode == _Mode.finish ? '3 to 32 letters, numbers or underscores' : null),
              autofillHints: [_mode == _Mode.finish ? AutofillHints.newUsername : AutofillHints.username],
              onSubmitted: _mode == _Mode.finish ? (_) => _submit() : null),
            if (_mode != _Mode.finish) ...[
              const SizedBox(height: Space.md),
              TextField(controller: _password, enabled: !_busy, obscureText: true, decoration: const InputDecoration(labelText: 'Password'),
                autofillHints: [_mode == _Mode.register ? AutofillHints.newPassword : AutofillHints.password], onSubmitted: (_) => _submit()),
            ],
          ],
          if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.md),
            child: Semantics(liveRegion: true, child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
          const SizedBox(height: Space.xl),
          FilledButton(onPressed: _busy ? null : _submit, child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Text(switch (_mode) {
                  _Mode.recover => 'Continue recovery',
                  _Mode.finish => 'Create account',
                  _ => 'Send OTP',
                })),
          const SizedBox(height: Space.md),
          ..._links(),
        ],
      )))),
    );
  }

  List<Widget> _links() {
    Widget link(String label, VoidCallback onTap) => TextButton(onPressed: _busy ? null : onTap, child: Text(label));
    return switch (_mode) {
      _Mode.phone => [
        link('Use username and password instead', () => _switch(_Mode.login)),
        if (widget.lifecycle) link('Recover a deactivated account', () => _switch(_Mode.recover)),
      ],
      _Mode.finish => const [],
      _Mode.register => [
        link('Already have an account? Log in', () => _switch(_Mode.login)),
        link('Use your phone number instead', () => _switch(_Mode.phone)),
      ],
      _Mode.login => [
        link('New to Groupify? Create an account', () => _switch(_Mode.register)),
        link('Use your phone number instead', () => _switch(_Mode.phone)),
        if (widget.lifecycle) link('Recover a deactivated account', () => _switch(_Mode.recover)),
      ],
      _Mode.recover => [
        link(_recoverByPhone ? 'Recover with username and password instead' : 'Recover with your phone number instead',
          () => setState(() { _recoverByPhone = !_recoverByPhone; _error = null; })),
        link('Back to log in', () => _switch(_recoverByPhone ? _Mode.phone : _Mode.login)),
      ],
    };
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

/// One onboarding slide (02): its photo, headline and line of text.
typedef _Slide = ({String image, String title, String body});

/// The three onboarding slides (D10, approved 2026-12-19). Each describes only what the app does today.
const _slides = <_Slide>[
  (image: 'assets/images/onboarding-ride.jpg', title: 'Ride. Explore.\nBelong.',
    body: 'Plan rides with your group, stay connected on the road and keep everyone safe.'),
  (image: 'assets/images/ride-lake.jpg', title: 'Stay together.\nStay safe.',
    body: 'Share your live location with your ride group, only when you choose to. One tap on SOS alerts your ride leaders.'),
  (image: 'assets/images/ride-sunset.jpg', title: 'Talk to\nyour crew.',
    body: 'Chat with everyone on the ride and get community announcements in one place.'),
];

/// 02 · Onboarding: three slides that swipe, with page dots, and Get Started and Log in below them.
class _Welcome extends StatefulWidget {
  const _Welcome({required this.onStart});
  final ValueChanged<bool> onStart;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  final _pages = PageController();
  var _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(fit: StackFit.expand, children: [
        PageView.builder(
          controller: _pages,
          itemCount: _slides.length,
          onPageChanged: (page) => setState(() => _page = page),
          itemBuilder: (context, index) => Stack(fit: StackFit.expand, children: [
            Image.asset(_slides[index].image, fit: BoxFit.cover, alignment: Alignment.topCenter),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xE60B0B0D), AppColors.ink], stops: [0.35, 0.62, 1]))),
            SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(
              // Room below for the dots and the buttons, which stay put while the slides move.
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, 190),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Spacer(),
                Semantics(header: true, child: Text(_slides[index].title, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 36,
                  height: 1.15, fontWeight: FontWeight.w800, color: Colors.white))),
                const SizedBox(height: Space.md),
                Text(_slides[index].body, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 16, height: 1.5, color: Color(0xFFC4C8CF))),
              ]),
            )))),
          ]),
        ),
        Align(alignment: Alignment.bottomCenter, child: SafeArea(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(label: 'Slide ${_page + 1} of ${_slides.length}', excludeSemantics: true, child: Row(children: [
              for (var i = 0; i < _slides.length; i++) GestureDetector(
                onTap: () => reduceMotion ? _pages.jumpToPage(i)
                    : _pages.animateToPage(i, duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                child: AnimatedContainer(
                  duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                  margin: const EdgeInsets.only(right: Space.sm),
                  width: i == _page ? 24 : 8, height: 8,
                  decoration: BoxDecoration(color: i == _page ? Colors.white : const Color(0x66FFFFFF), borderRadius: BorderRadius.circular(4)),
                ),
              ),
            ])),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: () => widget.onStart(true), child: const Row(mainAxisAlignment: MainAxisAlignment.center,
              children: [Text('Get Started'), SizedBox(width: Space.sm), Icon(Icons.arrow_forward, size: 20)])),
            const SizedBox(height: Space.md),
            Center(child: TextButton(onPressed: () => widget.onStart(false),
              child: const Text.rich(TextSpan(text: 'Already have an account? ', style: TextStyle(color: Color(0xFFC4C8CF), fontWeight: FontWeight.w500),
                children: [TextSpan(text: 'Log in', style: TextStyle(color: Color(0xFF7EA2FF), fontWeight: FontWeight.w700))])))),
          ]),
        )))),
      ]),
    );
  }
}
