import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Rider details (name, riding type, vehicle) and sign out.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _name = TextEditingController();
  final _vehicle = TextEditingController();
  RiderType? _type;
  Profile? _profile;
  bool _loaded = false;
  ApiException? _error;
  bool _saving = false;
  bool _signingOut = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  @override
  void dispose() {
    _name.dispose();
    _vehicle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final auth = AuthScope.read(context);
    setState(() { _error = null; _loaded = false; });
    try {
      await auth.api.bootstrap();
      final profile = await auth.api.profile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _name.text = profile?.displayName ?? auth.account?.displayName ?? '';
        _vehicle.text = profile?.vehicleDescription ?? '';
        _type = profile?.riderType;
        _loaded = true;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    if (name.isEmpty || name.characters.length > 80 || _type == null) {
      messenger.showSnackBar(const SnackBar(content: Text('Add a name of up to 80 characters and choose your riding type.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final vehicle = _vehicle.text.trim();
      final saved = await AuthScope.read(context).api.saveProfile(displayName: name, riderType: _type!,
        vehicleDescription: vehicle.isEmpty ? null : vehicle, current: _profile);
      if (!mounted) return;
      setState(() => _profile = saved);
      messenger.showSnackBar(const SnackBar(content: Text('Details saved')));
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.kind == ApiFailure.conflict
          ? 'Your details changed on another device. Reload before saving again.' : error.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    final auth = AuthScope.read(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _signingOut = true);
    try {
      await auth.signOut();
      navigator.popUntil((route) => route.isFirst);
    } on ApiException {
      messenger.showSnackBar(const SnackBar(content: Text('Could not sign out. Please try again.')));
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: PageBody(children: [
      ScreenTitle('Settings', onBack: () => Navigator.of(context).pop()),
      const Text('Rider details', style: AppText.section),
      if (!_loaded && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading your details…'),
      if (_error != null) InlineState(kind: StateKind.error, title: 'Rider details unavailable', message: _error!.message,
        actionLabel: 'Retry', onAction: _load),
      if (_loaded) ...[
        TextField(controller: _name, enabled: !_saving, maxLength: 80, textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Display name')),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Riding type', style: AppText.label),
          const SizedBox(height: Space.sm),
          SegmentTabs<RiderType?>(value: _type, onChanged: _saving ? (_) {} : (value) => setState(() => _type = value),
            options: const [(RiderType.motorcycle, 'Motorcycle'), (RiderType.bicycle, 'Bicycle')]),
        ]),
        TextField(controller: _vehicle, enabled: !_saving, maxLength: 160,
          decoration: const InputDecoration(labelText: 'Vehicle (optional)', hintText: 'e.g. Royal Enfield Classic 350')),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save details')),
      ],
      const SizedBox(height: Space.lg),
      const Text('Account', style: AppText.section),
      OutlinedButton.icon(onPressed: _signingOut ? null : _signOut, icon: const Icon(Icons.logout),
        label: Text(_signingOut ? 'Signing out…' : 'Sign out')),
    ]));
  }
}
