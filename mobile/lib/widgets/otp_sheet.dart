import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme.dart';

/// How long a rider waits before asking for another code; the server allows one code per 30 seconds per number.
const resendWait = Duration(seconds: 30);

/// Opens [sheet] from the bottom. It closes with true once its code was accepted.
Future<bool?> showOtpSheet(BuildContext context, OtpSheet sheet) => showModalBottomSheet<bool>(context: context,
  isScrollControlled: true, showDragHandle: true, backgroundColor: AppColors.surface, builder: (_) => sheet);

/// The "Enter OTP" bottom sheet of the log in design (03): six digits, then [action].
class OtpSheet extends StatefulWidget {
  const OtpSheet({super.key, required this.title, required this.note, required this.action, required this.submit,
    this.describe, this.resend});
  final String title;

  /// Where the code went, and in development what it is.
  final String note;
  final String action;

  /// Sends the code. The sheet closes with true once it succeeds.
  final Future<void> Function(String code) submit;

  /// Explains a refusal; by default a 401 means a wrong or expired code.
  final String Function(ApiException error)? describe;

  /// Asks for a new code, offered after [resendWait]. Null when a new code needs the form again.
  final Future<void> Function()? resend;

  @override
  State<OtpSheet> createState() => _OtpSheetState();
}

class _OtpSheetState extends State<OtpSheet> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _info;
  Timer? _timer;
  int _wait = 0;

  @override
  void initState() {
    super.initState();
    if (widget.resend != null) _startWait();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startWait() {
    _timer?.cancel();
    _wait = resendWait.inSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _wait -= 1);
      if (_wait <= 0) timer.cancel();
    });
  }

  Future<void> _verify() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _error = null; _info = null; });
    try {
      await widget.submit(_code.text);
      navigator.pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = widget.describe?.call(error) ?? switch (error.kind) {
          ApiFailure.authentication => 'That code is not right or has expired.',
          ApiFailure.rateLimited => 'Too many attempts. Wait a few minutes and try again.',
          _ => error.message,
        };
      });
    }
  }

  Future<void> _resend() async {
    setState(() { _busy = true; _error = null; _info = null; });
    try {
      await widget.resend!();
      if (!mounted) return;
      _code.clear();
      setState(() { _busy = false; _info = 'A new code is on its way.'; });
      _startWait();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.kind == ApiFailure.rateLimited ? 'Too many codes for this number. Wait a few minutes and try again.' : error.message;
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
        Text(widget.note, style: AppText.muted),
        const SizedBox(height: Space.xl),
        TextField(controller: _code, autofocus: true, enabled: !_busy, keyboardType: TextInputType.number, maxLength: 6,
          textAlign: TextAlign.center, autofillHints: const [AutofillHints.oneTimeCode],
          style: const TextStyle(fontFamily: 'Montserrat', fontSize: 28, letterSpacing: 16, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(counterText: '', hintText: '······'), onSubmitted: (_) => _verify()),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
          child: Semantics(liveRegion: true, child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
        if (_info != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
          child: Semantics(liveRegion: true, child: Text(_info!, style: AppText.muted.copyWith(color: AppColors.successText)))),
        const SizedBox(height: Space.xl),
        FilledButton(onPressed: _busy ? null : _verify, child: _busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
            : Text(widget.action)),
        if (widget.resend != null) ...[
          const SizedBox(height: Space.sm),
          Center(child: TextButton(onPressed: _busy || _wait > 0 ? null : _resend,
            child: Text(_wait > 0 ? 'Resend code in 0:${_wait.toString().padLeft(2, '0')}' : 'Resend code'))),
        ],
      ]),
    );
  }
}

/// The note under an OTP sheet's title for a code sent to [phone]. No SMS provider is approved yet (OD-04), so servers
/// send nothing and accept 222222.
String phoneCodeNote(String phone) => 'Sent to $phone. In development no SMS is sent and the code is 222222.';
