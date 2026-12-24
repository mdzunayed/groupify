import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import 'common.dart';
import 'motion.dart';
import 'sheets.dart';

/// How the invite sheet shares a code; tests replace it.
typedef ShareText = Future<void> Function(String text);

Future<void> _systemShare(String text) async { await SharePlus.instance.share(ShareParams(text: text)); }

/// The message a shared code goes out with.
String inviteMessage(String community, Invite invite) =>
    'Join $community on Groupify with the code ${invite.display}. In the app, open Groups, then Join with a code. '
    'It works until ${rideWhen(invite.expiresAt)}.';

/// "Invite riders" for a community's Leaders and Co-leaders (ADR-079): its code, when it stops working, and ways to share,
/// replace or turn it off.
Future<void> showInviteSheet(BuildContext context, {required Community community, ShareText? share}) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, sheetAnimationStyle: Motion.sheetFor(context),
      builder: (_) => InviteSheet(community: community, share: share ?? _systemShare));

class InviteSheet extends StatefulWidget {
  const InviteSheet({super.key, required this.community, required this.share});
  final Community community;
  final ShareText share;

  @override
  State<InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<InviteSheet> {
  Invite? _invite;
  bool _loaded = false;
  bool _busy = false;
  ApiException? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    setState(() { _error = null; _loaded = false; });
    try {
      final invite = await AuthScope.read(context).api.invite(widget.community.id);
      if (mounted) setState(() { _invite = invite; _loaded = true; });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _run(Future<void> Function(ApiClient api) action) async {
    final api = AuthScope.read(context).api;
    setState(() { _busy = true; _error = null; });
    try {
      await action(api);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _make() => _run((api) async {
    final invite = await api.createInvite(widget.community.id);
    if (mounted) setState(() { _invite = invite; _loaded = true; });
  });

  Future<void> _replace() async {
    final sure = await showConfirmSheet(context, title: 'Make a new code?', danger: false,
      message: 'The code ${_invite!.display} stops working. Riders who already joined stay in ${widget.community.name}.',
      confirmLabel: 'Make a new code', cancelLabel: 'Keep this code');
    if (sure && mounted) await _make();
  }

  Future<void> _turnOff() async {
    final sure = await showConfirmSheet(context, title: 'Turn off this code?',
      message: 'Nobody else can join with ${_invite!.display}. Riders who already joined stay in ${widget.community.name}.',
      confirmLabel: 'Turn off', cancelLabel: 'Keep it');
    if (!sure || !mounted) return;
    await _run((api) async {
      await api.revokeInvite(widget.community.id);
      if (mounted) setState(() => _invite = null);
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _invite!.display));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Code copied.')));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final invite = _invite;
    return SheetBody(children: [
      const SizedBox(height: Space.xl),
      const SheetTitle('Invite riders'),
      const SizedBox(height: Space.sm),
      Text('Anyone who enters the code in Groups › Join with a code joins ${widget.community.name} as a Member.',
        style: context.type.muted),
      const SizedBox(height: Space.lg),
      if (!_loaded && _error == null) const InlineState(kind: StateKind.loading, title: 'Finding the invite code…'),
      if (!_loaded && _error != null) InlineState.forError(_error!, title: 'The invite code could not be loaded', onRetry: _load),
      if (_loaded && invite == null) ...[
        const InlineState(icon: Icons.vpn_key_outlined, title: 'No invite code yet',
          message: 'Make a code to share with your riders. It works for seven days.'),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _busy ? null : _make, child: Text(_busy ? 'Making a code…' : 'Make a code')),
      ],
      if (_loaded && invite != null) ...[
        Container(
          padding: const EdgeInsets.symmetric(vertical: Space.lg, horizontal: Space.md),
          decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(Radii.card)),
          child: Column(children: [
            Semantics(label: 'Invite code ${invite.code.split('').join(' ')}', excludeSemantics: true,
              child: SelectableText(invite.display, textAlign: TextAlign.center,
                style: AppText.display.copyWith(fontSize: 44, letterSpacing: 4, color: c.text))),
            const SizedBox(height: Space.xs),
            Text('Works until ${rideWhen(invite.expiresAt)}', textAlign: TextAlign.center, style: context.type.caption),
          ]),
        ),
        const SizedBox(height: Space.lg),
        FilledButton.icon(onPressed: _busy ? null : () => widget.share(inviteMessage(widget.community.name, invite)),
          icon: const Icon(Icons.share_outlined), label: const Text('Share')),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(onPressed: _busy ? null : _copy, icon: const Icon(Icons.copy_rounded), label: const Text('Copy code'),
          style: GButtons.outlinedText(context, minimumSize: const Size.fromHeight(56))),
        const SizedBox(height: Space.sm),
        Row(children: [
          Expanded(child: TextButton(onPressed: _busy ? null : _replace, child: const Text('New code'))),
          Expanded(child: TextButton(onPressed: _busy ? null : _turnOff, style: GButtons.dangerText(context), child: const Text('Turn off'))),
        ]),
      ],
      if (_loaded && _error != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text(_error!.message, style: context.type.muted.copyWith(color: c.dangerText))),
    ]);
  }
}

/// Uppercase letters and digits only, eight at most, shown as two groups of four: "7k4qm2" becomes "7K4Q-M2".
class InviteCodeFormatter extends TextInputFormatter {
  const InviteCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final raw = newValue.text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    final code = raw.length > 8 ? raw.substring(0, 8) : raw;
    final text = code.length > 4 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

/// The result of joining: the community, and whether the rider was already in it.
typedef JoinResult = ({Community community, bool alreadyMember});

/// "Join with a code" on Groups: resolves to the community the rider joined, or null when they close it.
Future<JoinResult?> showJoinSheet(BuildContext context) => showModalBottomSheet<JoinResult>(context: context,
  isScrollControlled: true, useSafeArea: true, sheetAnimationStyle: Motion.sheetFor(context), builder: (_) => const JoinCommunitySheet());

class JoinCommunitySheet extends StatefulWidget {
  const JoinCommunitySheet({super.key});

  @override
  State<JoinCommunitySheet> createState() => _JoinCommunitySheetState();
}

class _JoinCommunitySheetState extends State<JoinCommunitySheet> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  String get _typed => _code.text.replaceAll('-', '');

  Future<void> _join() async {
    if (_typed.length != 8 || _busy) return;
    final navigator = Navigator.of(context);
    final api = AuthScope.read(context).api;
    setState(() { _busy = true; _error = null; });
    try {
      if (api.appAccountId == null) await api.bootstrap();
      navigator.pop(await api.joinWithCode(_typed));
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.kind) {
          ApiFailure.notFound => 'That code does not work. It may have expired or been turned off. Ask your leader for a new one.',
          ApiFailure.rateLimited => 'Too many wrong codes. Wait 15 minutes, then try again.',
          ApiFailure.invalid => 'Check the code and try again.',
          _ => error.message,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetBody(children: [
        const SizedBox(height: Space.xl),
        const SheetTitle('Join a community'),
        const SizedBox(height: Space.sm),
        Text('Enter the code a Leader or Co-leader shared with you.', style: context.type.muted),
        const SizedBox(height: Space.lg),
        TextField(controller: _code, autofocus: true, enabled: !_busy, textAlign: TextAlign.center,
          autocorrect: false, enableSuggestions: false, textCapitalization: TextCapitalization.characters,
          keyboardType: TextInputType.visiblePassword, inputFormatters: const [InviteCodeFormatter()],
          style: AppText.figure.copyWith(letterSpacing: 4),
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _join(),
          decoration: InputDecoration(labelText: 'Invite code', hintText: '7K4Q-M2XP', errorText: _error, errorMaxLines: 3)),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _busy || _typed.length != 8 ? null : _join, child: Text(_busy ? 'Joining…' : 'Join')),
      ]),
    );
  }
}
