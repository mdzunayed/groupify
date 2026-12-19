import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../auth/phone.dart';
import '../config.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'account_closure_screen.dart';
import 'phone_number_screen.dart';

/// Picks a picture from the phone's gallery, or returns null when the rider cancels.
typedef PhotoPicker = Future<Uint8List?> Function();

/// The system photo picker (no storage permission on Android). Large pictures are scaled down on the phone first, so
/// less mobile data is used; the server crops the result to a square.
Future<Uint8List?> pickFromGallery() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 85,
    requestFullMetadata: false);
  return file?.readAsBytes();
}

/// Rider details (name, riding type, vehicle), profile picture, sign out and, on development servers, deactivation and
/// deletion requests.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.pickPhoto = pickFromGallery, this.lifecycle = accountLifecycle});

  /// Where a new profile picture comes from: the gallery, unless a test supplies one.
  final PhotoPicker pickPhoto;

  /// Whether to offer Deactivate account and Delete account.
  final bool lifecycle;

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
  Uint8List? _photo;
  bool _photoBusy = false;
  bool _photoUnknown = false;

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
      Uint8List? photo;
      var photoUnknown = false;
      if (profile != null) {
        try {
          photo = await auth.api.profilePhoto();
        } on ApiException {
          photoUnknown = true;
        }
      }
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _photo = photo;
        _photoUnknown = photoUnknown;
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

  Future<void> _choosePhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    final api = AuthScope.read(context).api;
    setState(() => _photoBusy = true);
    try {
      final Uint8List? bytes;
      try {
        bytes = await widget.pickPhoto();
      } catch (_) {
        messenger..hideCurrentSnackBar()..showSnackBar(const SnackBar(content: Text('The picture could not be opened. Try another one.')));
        return;
      }
      if (bytes == null) return;
      if (photoType(bytes) == null || bytes.length > maxPhotoBytes) {
        messenger..hideCurrentSnackBar()..showSnackBar(const SnackBar(content: Text('Choose a JPEG or PNG picture under 3 MB.')));
        return;
      }
      await api.saveProfilePhoto(bytes);
      // Show the server's cropped copy, which is what other screens show.
      final saved = await api.profilePhoto();
      if (!mounted) return;
      setState(() { _photo = saved; _photoUnknown = saved == null; });
      messenger..hideCurrentSnackBar()..showSnackBar(const SnackBar(content: Text('Picture saved')));
    } on ApiException catch (error) {
      messenger..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(switch (error.kind) {
        ApiFailure.invalid => 'Choose a JPEG or PNG picture under 3 MB.',
        ApiFailure.notFound => 'Save your rider details first, then add a picture.',
        _ => 'The picture was not saved. ${error.message}',
      })));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    final messenger = ScaffoldMessenger.of(context);
    final api = AuthScope.read(context).api;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Remove your profile picture?'),
      content: const Text('Riders will see your initial instead. You can add a picture again at any time.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
      ]));
    if (confirmed != true || !mounted) return;
    setState(() => _photoBusy = true);
    try {
      await api.removeProfilePhoto();
      if (!mounted) return;
      setState(() { _photo = null; _photoUnknown = false; });
      messenger..hideCurrentSnackBar()..showSnackBar(const SnackBar(content: Text('Picture removed')));
    } on ApiException catch (error) {
      messenger..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text('The picture was not removed. ${error.message}')));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Widget _photoSection() {
    final name = _name.text.trim();
    final canEdit = _profile != null && !_photoBusy && !_saving;
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Semantics(image: true, label: _photo == null ? 'No profile picture' : 'Your profile picture', excludeSemantics: true,
        child: CircleAvatar(radius: 40, backgroundColor: AppColors.accentSoft,
          foregroundImage: _photo == null ? null : MemoryImage(_photo!),
          child: _photoBusy ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Text(name.isEmpty ? 'R' : name.characters.first.toUpperCase(),
                style: const TextStyle(fontFamily: 'Montserrat', fontSize: 32, fontWeight: FontWeight.w800, color: AppColors.brand)))),
      const SizedBox(width: Space.lg),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: Space.sm, runSpacing: Space.xs, children: [
          OutlinedButton.icon(onPressed: canEdit ? _choosePhoto : null, icon: const Icon(Icons.photo_library_outlined),
            label: Text(_photoBusy ? 'Saving…' : _photo == null ? 'Add picture' : 'Change picture')),
          if (_photo != null) TextButton(onPressed: canEdit ? _removePhoto : null, child: const Text('Remove')),
        ]),
        const SizedBox(height: Space.xs),
        Text(_profile == null ? 'Save your rider details first, then add a picture.'
            : _photoUnknown ? 'Your current picture could not be loaded.'
            : 'JPEG or PNG, up to 3 MB. It is cropped to a square from the centre.',
          style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
      ])),
    ]);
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
        _photoSection(),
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
      Builder(builder: (context) {
        final phone = AuthScope.of(context).account?.phone;
        return MenuRow(icon: Icons.phone_iphone, label: phone == null ? 'Add phone number' : 'Phone number',
          detail: phone == null ? null : displayPhone(phone), onTap: _signingOut ? null : () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const PhoneNumberScreen())));
      }),
      OutlinedButton.icon(onPressed: _signingOut ? null : _signOut, icon: const Icon(Icons.logout),
        label: Text(_signingOut ? 'Signing out…' : 'Sign out')),
      if (widget.lifecycle) Column(children: [
        MenuRow(icon: Icons.pause_circle_outline, label: 'Deactivate account',
          onTap: _signingOut ? null : () => _close(AccountClosure.deactivate)),
        MenuRow(icon: Icons.delete_outline, label: 'Delete account', danger: true,
          onTap: _signingOut ? null : () => _close(AccountClosure.delete)),
      ]),
    ]));
  }

  void _close(AccountClosure closure) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AccountClosureScreen(closure: closure)));
}
