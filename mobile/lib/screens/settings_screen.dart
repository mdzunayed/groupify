import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../config.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/member_avatar.dart';
import '../widgets/ride_art.dart';
import 'account_closure_screen.dart';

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

  /// The last save was refused because the details changed on another device; shown until they are reloaded.
  bool _conflict = false;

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
    setState(() { _error = null; _loaded = false; _conflict = false; });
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
      // A conflict stays on the page (design page 43), so the rider sees it until they reload.
      if (error.kind == ApiFailure.conflict) {
        if (mounted) setState(() => _conflict = true);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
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
        TextButton(onPressed: () => Navigator.pop(context, true), style: GButtons.dangerText(context), child: const Text('Remove')),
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
    final initials = memberInitials(_name.text.trim());
    final seed = AuthScope.of(context).account?.accountId ?? _name.text.trim();
    final canEdit = _profile != null && !_photoBusy && !_saving;
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Semantics(image: true, label: _photo == null ? 'No profile picture' : 'Your profile picture', excludeSemantics: true,
        child: CircleAvatar(radius: 40, backgroundColor: AppColors.avatars[stableHash(seed) % AppColors.avatars.length],
          foregroundImage: _photo == null ? null : MemoryImage(_photo!),
          child: _photoBusy ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : initials == null ? const Icon(Icons.person, size: 36, color: Colors.white)
              : Text(initials, style: const TextStyle(fontFamily: AppText.barlow, fontSize: 30, fontWeight: FontWeight.w700,
                  color: Colors.white)))),
      const SizedBox(width: Space.lg),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: Space.sm, runSpacing: Space.xs, children: [
          OutlinedButton.icon(onPressed: canEdit ? _choosePhoto : null, icon: const Icon(Icons.photo_library_outlined),
            label: Text(_photoBusy ? 'Saving…' : _photo == null ? 'Add picture' : 'Change picture')),
          if (_photo != null) TextButton(onPressed: canEdit ? _removePhoto : null, style: GButtons.dangerText(context),
            child: const Text('Remove')),
        ]),
        const SizedBox(height: Space.xs),
        Text(_profile == null ? 'Save your rider details first, then add a picture.'
            : _photoUnknown ? 'Your current picture could not be loaded.'
            : 'JPEG or PNG, up to 3 MB. It is cropped to a square from the centre.',
          style: context.type.caption.copyWith(fontWeight: FontWeight.w400)),
      ])),
    ]);
  }

  /// Signing out works offline: the session is cleared on this phone first and the server is told when it can be.
  Future<void> _signOut() async {
    final auth = AuthScope.read(context);
    final navigator = Navigator.of(context);
    setState(() => _signingOut = true);
    await auth.signOut();
    navigator.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    // Design page 43.
    return Scaffold(body: PageBody(children: [
      ScreenTitle('Settings', onBack: () => Navigator.of(context).pop()),
      if (!_loaded && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading your details…'),
      if (_error != null) InlineState.forError(_error!, title: 'Rider details unavailable', onRetry: _load),
      if (_loaded) ...[
        _photoSection(),
        _Labelled(label: 'Rider name', child: TextField(controller: _name, enabled: !_saving, maxLength: 80,
          textCapitalization: TextCapitalization.words, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Your name'))),
        _Labelled(label: 'You ride', merge: false, child: SegmentTabs<RiderType?>(value: _type,
          onChanged: _saving ? (_) {} : (value) => setState(() => _type = value),
          options: const [(RiderType.motorcycle, 'Motorcycle'), (RiderType.bicycle, 'Bicycle')])),
        _Labelled(label: 'Vehicle (optional)', child: TextField(controller: _vehicle, enabled: !_saving, maxLength: 160,
          decoration: const InputDecoration(hintText: 'e.g. Royal Enfield Classic 350'))),
        FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save details')),
        if (_conflict) InlineState(kind: StateKind.error, icon: Icons.refresh, title: 'Changed on another device',
          message: 'Load the latest details before you save.', actionLabel: 'Reload', onAction: _load),
      ],
      const SizedBox(height: Space.xs),
      OutlinedButton.icon(onPressed: _signingOut ? null : _signOut, icon: const Icon(Icons.logout),
        label: Text(_signingOut ? 'Signing out…' : 'Sign out')),
      if (widget.lifecycle) Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SubHeading('Your account'),
        const SizedBox(height: Space.sm),
        MenuRow(icon: Icons.lock_outline, label: 'Deactivate account',
          onTap: _signingOut ? null : () => _close(AccountClosure.deactivate)),
        MenuRow(icon: Icons.delete_outline, label: 'Delete account', danger: true,
          onTap: _signingOut ? null : () => _close(AccountClosure.delete)),
      ]),
      Text('Sign out works offline too.', style: context.type.caption),
    ]));
  }

  void _close(AccountClosure closure) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AccountClosureScreen(closure: closure)));
}

/// A field with its label above it, as the design draws them. The label and the field are read together.
class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child, this.merge = true});
  final String label;
  final Widget child;

  /// Off for a group of choices, which keep their own selected states.
  final bool merge;

  @override
  Widget build(BuildContext context) {
    final column = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: AppText.label),
      const SizedBox(height: Space.sm),
      child,
    ]);
    return merge ? MergeSemantics(child: column) : column;
  }
}
