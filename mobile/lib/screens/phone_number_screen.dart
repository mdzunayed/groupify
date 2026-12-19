import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../auth/phone.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/otp_sheet.dart';
import '../widgets/phone_field.dart';

/// Adds a phone number to the account, or changes it, once a code to that phone is right. The rider can then log in
/// with the number instead of a username and password.
class PhoneNumberScreen extends StatefulWidget {
  const PhoneNumberScreen({super.key});

  @override
  State<PhoneNumberScreen> createState() => _PhoneNumberScreenState();
}

class _PhoneNumberScreenState extends State<PhoneNumberScreen> {
  PhoneCountry _country = phoneCountries.first;
  final _phone = TextEditingController();
  bool _busy = false;
  bool _saved = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final auth = AuthScope.read(context);
    final phone = internationalPhone(_country, _phone.text);
    if (phone == null) {
      setState(() => _error = _phone.text.trim().isEmpty ? 'Enter your phone number.' : _country.code == '+880'
          ? 'Enter a Bangladesh mobile number, such as 01712 345678.' : 'Check the phone number. Include the area or mobile code.');
      return;
    }
    setState(() { _busy = true; _error = null; _saved = false; });
    try {
      var challenge = await auth.startPhoneLink(phone);
      if (!mounted) return;
      setState(() => _busy = false);
      final done = await showOtpSheet(context, OtpSheet(title: 'Enter OTP', note: phoneCodeNote(displayPhone(phone)),
        action: 'Verify & Save', submit: (code) => auth.confirmPhoneLink(challenge, code),
        resend: () async { challenge = await auth.startPhoneLink(phone); },
        describe: (error) => switch (error.kind) {
          ApiFailure.authentication => 'That code is not right or has expired.',
          ApiFailure.conflict => 'Another account already uses this number.',
          _ => error.message,
        }));
      if (done == true && mounted) setState(() { _saved = true; _phone.clear(); });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.kind) {
          ApiFailure.invalid => 'Check the phone number and try again.',
          ApiFailure.rateLimited => 'A code was sent to this number moments ago. Wait 30 seconds, or a few minutes after several tries.',
          ApiFailure.authentication => 'Your session has ended. Log in again.',
          ApiFailure.unavailable => 'Phone numbers cannot be added on this server right now.',
          _ => error.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AuthScope.of(context).account;
    final current = account?.phone;
    return PopScope(canPop: !_busy, child: Scaffold(body: PageBody(children: [
      ScreenTitle('Phone number', onBack: () => Navigator.of(context).maybePop()),
      if (current != null)
        OutlineCard(padding: const EdgeInsets.all(Space.lg), child: Row(children: [
          const Icon(Icons.phone_iphone, color: AppColors.textMuted),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(displayPhone(current), style: AppText.title),
            const Text('You can log in with this number and a code.', style: AppText.muted),
          ])),
        ])),
      if (_saved) const InlineState(icon: Icons.check_circle_outline, title: 'Phone number saved',
        message: 'Next time, log in with your phone number and a code.'),
      Text(current == null
          ? 'Add your mobile number to log in with a code instead of your username and password.'
          : account?.hasPassword == false
              ? 'To change your number, enter the new one. You log in with it from then on.'
              : 'To change your number, enter the new one.', style: AppText.muted),
      PhoneField(country: _country, onCountry: (value) => setState(() => _country = value), controller: _phone,
        enabled: !_busy, onSubmitted: (_) => _busy ? null : _send()),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText))),
      FilledButton(onPressed: _busy ? null : _send, child: _busy
          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
          : const Text('Send OTP')),
    ])));
  }
}
