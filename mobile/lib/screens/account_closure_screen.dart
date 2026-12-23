import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/code_cells.dart';
import '../widgets/common.dart';

enum AccountClosure { deactivate, delete }

/// Deactivates the account, or requests its deletion, after the rider confirms with their password and then a code.
/// Development and test servers only (see `accountLifecycle` in config.dart).
class AccountClosureScreen extends StatefulWidget {
  const AccountClosureScreen({super.key, required this.closure});
  final AccountClosure closure;

  @override
  State<AccountClosureScreen> createState() => _AccountClosureScreenState();
}

class _AccountClosureScreenState extends State<AccountClosureScreen> {
  final _password = TextEditingController();
  final _code = TextEditingController();
  String? _challengeId;
  bool _busy = false;
  String? _error;

  bool get _deletion => widget.closure == AccountClosure.delete;

  @override
  void dispose() {
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password.');
      return;
    }
    final auth = AuthScope.read(context);
    setState(() { _busy = true; _error = null; });
    try {
      final challenge = _deletion ? await auth.startDeletion(_password.text) : await auth.startDeactivation(_password.text);
      if (!mounted) return;
      _password.clear();
      setState(() { _challengeId = challenge; _busy = false; });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.kind) {
          ApiFailure.authentication => 'That password is not right, or your session has ended.',
          ApiFailure.invalid => 'Passwords have 10 to 128 characters. Check it and try again.',
          _ => _failure(error),
        };
      });
    }
  }

  Future<void> _confirm() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    final auth = AuthScope.read(context);
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _error = null; });
    try {
      if (_deletion) {
        await auth.confirmDeletion(_challengeId!, _code.text);
      } else {
        await auth.confirmDeactivation(_challengeId!, _code.text);
      }
      // The rider is signed out now; the sign-in screen underneath says what happened and until when.
      navigator.popUntil((route) => route.isFirst);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.kind) {
          ApiFailure.authentication => 'That code is not right or has expired. Check it, or start again.',
          ApiFailure.invalid => 'Check the code and try again.',
          ApiFailure.conflict => _deletion ? 'The deletion request could not be completed. Start again.'
              : 'Your account could not be deactivated right now. Start again.',
          ApiFailure.network || ApiFailure.protocol => 'The result could not be confirmed. Check your connection and try again.',
          _ => _failure(error),
        };
      });
    }
  }

  String _failure(ApiException error) => switch (error.kind) {
    ApiFailure.rateLimited => 'Too many attempts. Wait a few minutes and try again.',
    ApiFailure.unavailable => _deletion ? 'Deletion requests are not available on this server right now.'
        : 'Deactivation is not available on this server right now.',
    _ => error.message,
  };

  void _startAgain() => setState(() { _challengeId = null; _code.clear(); _error = null; });

  @override
  Widget build(BuildContext context) {
    final username = AuthScope.of(context).account?.username;
    final codeStep = _challengeId != null;
    // While a request is out, leaving would hide its result, so back waits for it.
    // Design page 45.
    return PopScope(canPop: !_busy, child: Scaffold(body: PageBody(children: [
      ScreenTitle(_deletion ? 'Delete account' : 'Deactivate account', onBack: () => Navigator.of(context).maybePop()),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(_deletion ? 'Leaving the group for good?' : 'Taking a break from riding?', style: AppText.name)),
        const SizedBox(height: Space.sm),
        Text(codeStep
            ? 'Confirm with your code to ${_deletion ? 'request deletion' : 'deactivate'}. Nothing changes until you do.'
            : 'Confirm with your password, then a code. Nothing changes until you do.', style: context.type.muted),
      ]),
      OutlineCard(padding: const EdgeInsets.all(Space.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Point(icon: Icons.logout, text: _deletion
            ? 'You are signed out on every device now, and nobody can use the account.'
            : 'You are signed out on every device, and nobody can use the account.'),
        _Point(icon: _deletion ? Icons.delete_outline : Icons.inventory_2_outlined, text: _deletion
            ? 'Your personal data is deleted after the 30-day recovery period. Deletion is not immediate.'
            : 'Your account, rides and shared ride data are kept.'),
        _Point(icon: Icons.restore, text: _deletion
            ? 'Until then you can still recover the account from the log in screen with your password and a code.'
            : 'You can recover it within 30 days from the log in screen with your password and a code.'),
        if (_deletion) const _Point(icon: Icons.shield_outlined,
          text: 'Shared ride and safety records may be kept or redacted under the retention policy or a legal hold.'),
      ])),
      if (!codeStep) ...[
        TextField(controller: _password, enabled: !_busy, obscureText: true, autofillHints: const [AutofillHints.password],
          decoration: const InputDecoration(labelText: 'Confirm your password'), onSubmitted: (_) => _busy ? null : _start()),
        if (_error != null) _ErrorText(_error!),
        FilledButton(onPressed: _busy ? null : _start, child: _busy ? const _Spinner() : const Text('Continue')),
        _keep(),
      ] else ...[
        Text('Enter the code for ${username ?? 'your account'}. In development the code is 222222.', style: context.type.muted),
        CodeCells(controller: _code, autofocus: true, enabled: !_busy, label: 'Enter the 6-digit code',
          onSubmitted: (_) => _busy ? null : _confirm()),
        if (_error != null) _ErrorText(_error!),
        FilledButton(onPressed: _busy ? null : _confirm,
          style: GButtons.danger(context),
          child: _busy ? _Spinner(color: context.colors.dangerText) : Text(_deletion ? 'Request deletion' : 'Deactivate account')),
        _keep(),
        TextButton(onPressed: _busy ? null : _startAgain, style: TextButton.styleFrom(foregroundColor: context.colors.textMuted),
          child: const Text('Start again')),
      ],
    ])));
  }

  /// Leaves without changing anything.
  Widget _keep() => OutlinedButton(onPressed: _busy ? null : () => Navigator.of(context).maybePop(), child: const Text('Keep my account'));
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: Row(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 22, color: context.colors.textMuted),
      const SizedBox(width: Space.md),
      Expanded(child: Text(text, style: AppText.body.copyWith(fontSize: 15))),
    ]));
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Semantics(liveRegion: true, child: Text(text, style: context.type.muted.copyWith(color: context.colors.dangerText)));
}

class _Spinner extends StatelessWidget {
  const _Spinner({this.color = Colors.white});
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: color));
}
