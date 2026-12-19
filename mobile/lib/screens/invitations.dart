import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Sharing a test puts in place of the phone's share sheet.
@visibleForTesting
Future<void> Function(String text)? debugShare;

Future<void> _share(String text) async {
  final share = debugShare;
  if (share != null) return share(text);
  await SharePlus.instance.share(ShareParams(text: text));
}

/// "Dec 26, 9:00 AM": when an invite code stops working.
String inviteExpiry(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '${shortDate(time)}, $hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}';
}

/// The message Share sends with an invite code. There is no web link yet, so it says where the code goes.
String inviteMessage(String communityName, Invitation invitation) =>
    'Join $communityName on Groupify. Open the app, go to Groups, tap the key icon and enter this invite code: '
    '${invitation.code} (it works until ${inviteExpiry(invitation.expiresAt)}).';

/// A Leader or Co-leader makes an invite code for [community] (ADR-085) and shares or copies it.
Future<void> showInviteSheet(BuildContext context, Community community) async {
  final api = AuthScope.read(context).api;
  final messenger = ScaffoldMessenger.of(context);
  final Invitation invitation;
  try {
    invitation = await api.createInvitation(community.id);
  } on ApiException catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(error.kind == ApiFailure.forbidden
        ? 'Only Leaders and Co-leaders can invite riders.' : error.message)));
    return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, useSafeArea: true,
    backgroundColor: AppColors.surface, builder: (context) => SafeArea(child: SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Invite riders to ${community.name}', style: AppText.section),
      const SizedBox(height: Space.sm),
      const Text('Anyone with this code can join as a Member, even while the community is private.', style: AppText.muted),
      const SizedBox(height: Space.lg),
      Semantics(label: 'Invite code ${invitation.code.split('').join(' ')}', excludeSemantics: true, child: Container(
        padding: const EdgeInsets.symmetric(vertical: Space.lg),
        decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(Radii.lg)),
        alignment: Alignment.center,
        child: FittedBox(child: SelectableText(invitation.code, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 26,
          fontWeight: FontWeight.w800, letterSpacing: 1.5, color: AppColors.text))),
      )),
      const SizedBox(height: Space.sm),
      Text('Works until ${inviteExpiry(invitation.expiresAt)}. It stops working sooner if you stop being a Leader or Co-leader.',
        style: AppText.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4)),
      const SizedBox(height: Space.lg),
      FilledButton.icon(onPressed: () => _share(inviteMessage(community.name, invitation)),
        icon: const Icon(Icons.share), label: const Text('Share')),
      const SizedBox(height: Space.sm),
      OutlinedButton.icon(onPressed: () async {
        await Clipboard.setData(ClipboardData(text: invitation.code));
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invite code copied.')));
      }, icon: const Icon(Icons.copy), label: const Text('Copy code')),
    ]),
  )));
}

/// A rider types or pastes an invite code, sees the community, and joins it (ADR-085). Returns the membership, or null
/// when they cancel or the code does not work.
Future<Community?> joinWithCode(BuildContext context) async {
  final api = AuthScope.read(context).api;
  final invited = await showDialog<(String, InvitedCommunity)>(context: context, builder: (_) => _CodeDialog(api: api));
  if (invited == null || !context.mounted) return null;
  final (code, community) = invited;
  final confirmed = community.joined || await showDialog<bool>(context: context, builder: (context) => AlertDialog(
    title: Text('Join ${community.name}?'),
    content: Text([
      members(community.memberCount),
      ?community.description,
      'You join as a Member. Its members will see your name and picture, and you will see its rides, announcements and members.',
    ].join('\n\n')),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
      TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Join')),
    ])) == true;
  if (!confirmed || !context.mounted) return null;
  try {
    return await api.acceptInvitation(code);
  } on ApiException catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.kind == ApiFailure.notFound
          ? 'This invite code has expired or no longer works. Ask for a new one.' : error.message)));
    }
    return null;
  }
}

class _CodeDialog extends StatefulWidget {
  const _CodeDialog({required this.api});
  final ApiClient api;

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final code = _code.text.trim();
    // 16 characters, with or without spaces and dashes; the server reads O, I and L as 0, 1 and 1.
    if (code.replaceAll(RegExp(r'[\s-]'), '').length != 16) {
      setState(() => _error = 'An invite code has 16 letters and numbers.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final invited = await widget.api.previewInvitation(code);
      if (mounted) Navigator.pop(context, (code, invited));
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = switch (error.kind) {
        ApiFailure.notFound => 'This invite code has expired or no longer works. Ask for a new one.',
        ApiFailure.invalid => 'That is not an invite code. Check it and try again.',
        _ => error.message,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Join with an invite code'),
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Enter the code a Leader or Co-leader sent you.', style: AppText.muted),
      const SizedBox(height: Space.md),
      TextField(controller: _code, autofocus: true, textCapitalization: TextCapitalization.characters, enabled: !_busy,
        maxLength: 24, onSubmitted: (_) => _check(),
        decoration: InputDecoration(hintText: 'XXXX-XXXX-XXXX-XXXX', counterText: '', errorText: _error, errorMaxLines: 3)),
    ]),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: _busy ? null : _check, child: Text(_busy ? 'Checking…' : 'Continue')),
    ],
  );
}
