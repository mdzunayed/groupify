import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/ride_names.dart';
import '../live/ride_chat.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/common.dart';
import '../widgets/member_avatar.dart';
import '../widgets/ride_art.dart';
import '../widgets/sheets.dart';

/// Ride chat for an active ride. Messages load when the rider opens it, refresh while it stays open in the foreground,
/// and are cleared when it closes. Delivery and read counts are acknowledgements from riders' apps, nothing more.
class RideChatScreen extends StatefulWidget {
  const RideChatScreen({super.key, required this.chat, required this.rideTitle, required this.canAnnounce});
  final RideChat chat;
  final String rideTitle;

  /// Whether to offer announcements (the ride's Leader). The server checks the role again on every post.
  final bool canAnnounce;

  @override
  State<RideChatScreen> createState() => _RideChatScreenState();
}

class _RideChatScreenState extends State<RideChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;
  bool _announcement = false;
  String? _inputProblem;
  int _shown = 0;

  RideChat get _chat => widget.chat;
  late final RideNames _names = RideNames.of(widget.chat.rideId);

  @override
  void initState() {
    super.initState();
    _chat.addListener(_changed);
    _names.addListener(_changed);
    unawaited(_names.refresh(_chat.api, _chat.communityId, _chat.rideId));
    // Opening notifies the live screen underneath, which must not happen while this route is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _chat.openChat(); });
    _lifecycle = AppLifecycleListener(onHide: _chat.close, onShow: _chat.openChat);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _chat.removeListener(_changed);
    _names.removeListener(_changed);
    // Closing clears the messages; it runs after this route is torn down, when listeners may rebuild.
    final chat = _chat;
    scheduleMicrotask(chat.close);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final returned = _chat.returned;
    if (returned != null) {
      // The server refused the text for good: give it back for editing.
      _chat.returned = null;
      _input.text = returned.text;
      _inputProblem = returned.problem;
    }
    final count = _chat.messages.length + _chat.drafts.length;
    if (count > _shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });
    }
    _shown = count;
    setState(() {});
  }

  Future<void> _send() async {
    final text = chatText(_input.text);
    if (text == null) {
      setState(() => _inputProblem = _input.text.trim().isEmpty ? 'Type a message first.'
          : _input.text.runes.length > chatTextLimit ? 'Messages can be up to $chatTextLimit characters.'
          : 'Remove the special control characters from the message.');
      return;
    }
    setState(() => _inputProblem = null);
    _input.clear();
    await _chat.send(text, announcement: widget.canAnnounce && _announcement);
  }

  /// Discarding cannot be undone, so it asks first (4.9).
  Future<void> _discard(PendingMessage draft) async {
    // Design page 42: the message is quoted, so the rider knows which one goes.
    final text = draft.text.characters.length > 120 ? '${draft.text.characters.take(117)}…' : draft.text;
    final confirmed = await showConfirmSheet(context, title: 'Discard this message?',
      message: '“$text” has not been sent. It is deleted from this ${_chat.persistent ? 'phone' : 'page'} and your ride '
          'will not see it.${draft.unclear ? ' If an earlier try already arrived, discarding does not unsend it.' : ''}',
      confirmLabel: 'Discard', cancelLabel: 'Keep');
    if (confirmed && mounted) _chat.discard(draft);
  }

  Future<void> _showReceipts(ChatMessage message) async {
    await showModalBottomSheet<void>(context: context, sheetAnimationStyle: Motion.sheetFor(context), showDragHandle: true, builder: (context) => _ReceiptSheet(chat: _chat, message: message));
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    final drafts = chat.drafts;
    final messages = chat.messages;
    final items = <Widget>[
      for (final (i, draft) in drafts.indexed.toList().reversed) _PendingBubble(pending: draft, oldest: i == 0,
        onRetry: chat.retry, onDiscard: () => _discard(draft)),
      for (final message in messages.reversed) _Bubble(message: message, sender: _names.name(message.senderAccountId),
        initials: memberInitials(_names.member(message.senderAccountId)?.displayName),
        leader: _names.member(message.senderAccountId)?.role == CommunityRole.leader,
        onTap: message.relation == ChatRelation.sender ? () => _showReceipts(message) : null),
    ];
    final ended = chat.ended;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: context.colors.surface,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Ride chat', style: AppText.section.copyWith(height: 1.1)),
          Text(widget.rideTitle, style: context.type.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
        actions: [
          Padding(padding: const EdgeInsets.only(right: Space.md), child: IconButton(tooltip: 'Refresh',
            onPressed: chat.open ? chat.refresh : null,
            style: IconButton.styleFrom(backgroundColor: context.colors.surfaceMuted, fixedSize: const Size(44, 44)),
            icon: Icon(Icons.refresh, color: context.colors.text))),
        ],
      ),
      body: SafeArea(top: false, child: Column(children: [
        if (ended != null) _Banner(text: '$ended Ride chat is closed.${chat.deletedOnEnd == 0 ? ''
            : ' ${chat.deletedOnEnd} unsent ${chat.deletedOnEnd == 1 ? 'message was' : 'messages were'} deleted from this '
              '${chat.persistent ? 'phone' : 'page'}, since ${chat.deletedOnEnd == 1 ? 'it' : 'they'} can no longer be sent.'}')
        else if (chat.storageProblem != null) _Banner(error: true, text: chat.storageProblem!, action: 'Retry',
          onAction: chat.retryStorage)
        else if (chat.error != null) _Banner(error: true,
          text: '${chat.error!.message} Messages are hidden until they load again.', action: 'Retry', onAction: chat.refresh),
        Expanded(child: messages.isEmpty && drafts.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(Space.xl), child: chat.loading || (!chat.open && ended == null)
                ? const CircularProgressIndicator()
                : Text(ended != null || chat.error != null ? '' : 'No messages yet. Say hello to the group.',
                    textAlign: TextAlign.center, style: context.type.muted)))
            : ListView(controller: _scroll, reverse: true, padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.sm),
                children: items)),
        if (messages.length >= 50) Padding(padding: EdgeInsets.symmetric(horizontal: Space.lg),
          child: Text('Showing the latest 50 messages.', style: context.type.caption)),
        if (drafts.isNotEmpty && !chat.persistent) Padding(padding: EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, 0),
          child: Text('In the web app, unsent messages are kept only while this page is open.', style: context.type.caption)),
        if (chat.unread.isNotEmpty || chat.readProblem != null) Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.lg, 0),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(chat.readProblem ?? '${chat.unread.length} ${chat.unread.length == 1 ? 'message was' : 'messages were'} sent to you',
              style: context.type.caption),
            TextButton(onPressed: chat.markingRead || chat.unread.isEmpty ? null : chat.markDisplayedRead,
              child: Text(chat.markingRead ? 'Marking…' : 'Mark displayed messages as read')),
          ])),
        if (ended == null) _Composer(
          controller: _input,
          problem: _inputProblem,
          enabled: chat.open && chat.draftsReady,
          canAnnounce: widget.canAnnounce,
          announcement: _announcement,
          onAnnouncement: (value) => setState(() => _announcement = value),
          onSend: _send,
          onChanged: () { if (_inputProblem != null) setState(() => _inputProblem = null); },
        ),
      ])),
    );
  }
}

String _clock(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '$hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'AM' : 'PM'}';
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.sender, this.initials, this.leader = false, this.onTap});
  final ChatMessage message;
  final String sender;
  final String? initials;
  final bool leader;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final mine = message.relation == ChatRelation.sender;
    final who = mine ? 'You' : sender;
    // Plain text only: message bodies are never interpreted as markup or links.
    if (message.announcement) return _announcement(context, who);
    final bubble = Material(
      color: mine ? AppColors.brand : context.colors.surfaceMuted,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm + 2),
        child: Text(message.body, style: AppText.body.copyWith(color: mine ? Colors.white : context.colors.text, height: 1.45)))),
    );
    final column = Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(bottom: 2, left: 4, right: 4), child: Text('$who · ${_clock(message.createdAt)}',
        style: context.type.caption)),
      bubble,
      if (mine) Padding(padding: const EdgeInsets.only(top: 2, right: 4), child: Text('Sent to the server · tap for acknowledgements',
        style: context.type.caption.copyWith(fontWeight: FontWeight.w500))),
    ]);
    return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(padding: const EdgeInsets.only(bottom: Space.md), child: mine ? column : Row(
        crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: _Initials(id: message.senderAccountId, initials: initials)),
          const SizedBox(width: Space.sm),
          Flexible(child: column),
        ])),
    ));
  }

  /// An announcement (design page 32): an ink card across the chat, with who sent it and the crown when they lead.
  Widget _announcement(BuildContext context, String who) => Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Semantics(container: true,
    child: Material(
      color: context.colors.announcement,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.campaign_outlined, size: 18, color: Colors.white),
            const SizedBox(width: Space.sm),
            Flexible(child: Text('Announcement from $who · ${_clock(message.createdAt)}', maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: AppText.sans, fontSize: 12, height: 1.3, fontWeight: FontWeight.w700, color: Colors.white))),
            if (leader) const Padding(padding: EdgeInsets.only(left: 6), child: Crown(size: 16, semanticLabel: 'Leader')),
          ]),
          const SizedBox(height: Space.xs),
          Text(message.body, style: AppText.section.copyWith(fontSize: 21, color: Colors.white)),
          if (message.relation == ChatRelation.sender) Padding(padding: const EdgeInsets.only(top: Space.xs),
            child: Text('Sent to the server · tap for acknowledgements', style: context.type.caption.copyWith(color: AppColors.nightMuted))),
        ]))),
    )));
}

/// A rider's initials on their own colour, or the person icon when they have not saved a name.
class _Initials extends StatelessWidget {
  const _Initials({required this.id, required this.initials});
  final String id;
  final String? initials;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CircleAvatar(radius: 16,
    backgroundColor: AppColors.avatars[stableHash(id) % AppColors.avatars.length],
    child: initials == null ? const Icon(Icons.person, size: 18, color: Colors.white)
        : Text(initials!, style: const TextStyle(fontFamily: AppText.barlow, fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white))));
}

/// A message written on this phone that the server has not confirmed yet (design page 32: a dashed edge). Only the
/// oldest one is sent; the others wait behind it, so the group sees them in the order they were written.
class _PendingBubble extends StatelessWidget {
  const _PendingBubble({required this.pending, required this.oldest, required this.onRetry, required this.onDiscard});
  final PendingMessage pending;
  final bool oldest;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final problem = pending.problem;
    final status = pending.sending ? 'Sending…'
        : problem != null ? '$problem${oldest && !pending.held ? ' Trying again automatically.' : ''}'
        : oldest ? 'Not sent yet. It goes out when chat connects.'
        : 'Waiting for the message above.';
    return Align(alignment: Alignment.centerRight, child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (pending.announcement) Padding(padding: EdgeInsets.only(bottom: 2, right: 4),
          child: Text('Announcement · not sent yet', style: context.type.caption)),
        CustomPaint(
          foregroundPainter: const DashedBorder(color: AppColors.brand, radius: Radii.button),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm + 2),
            decoration: BoxDecoration(color: context.colors.accentSoft, borderRadius: BorderRadius.circular(Radii.button)),
            child: Text(pending.text, style: AppText.body.copyWith(height: 1.45)),
          )),
        Semantics(liveRegion: problem != null, child: Padding(padding: const EdgeInsets.only(top: 2), child: Column(
          crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(status, textAlign: TextAlign.right,
              style: context.type.caption.copyWith(color: problem != null ? context.colors.dangerText : context.colors.noticeText)),
            if (!pending.sending) Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: onDiscard, style: TextButton.styleFrom(foregroundColor: context.colors.dangerText),
                child: const Text('Discard')),
              if (oldest) TextButton(onPressed: onRetry, child: Text(problem == null ? 'Send now' : 'Retry')),
            ]),
            if (oldest && pending.unclear && !pending.sending)
              Text('Retry sends the same message, so it cannot appear twice. Discarding does not unsend it if it already arrived.',
                textAlign: TextAlign.right, style: context.type.caption),
          ]))),
      ])),
    ));
  }
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.problem, required this.enabled, required this.canAnnounce,
    required this.announcement, required this.onAnnouncement, required this.onSend, required this.onChanged});
  final TextEditingController controller;
  final String? problem;
  final bool enabled;
  final bool canAnnounce;
  final bool announcement;
  final ValueChanged<bool> onAnnouncement;
  final VoidCallback onSend;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.sm),
    decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.colors.border))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      // Leader only, as before: the server checks the role again on every post.
      if (canAnnounce) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: Wrap(spacing: Space.sm,
        crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilterChip(
            selected: announcement,
            onSelected: enabled ? onAnnouncement : null,
            avatar: Icon(Icons.campaign_outlined, size: 18, color: announcement ? Colors.white : context.colors.text),
            showCheckmark: false,
            label: const Text('Send as announcement'),
          ),
          Text('Leader only', style: context.type.caption),
        ])),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: TextField(
          controller: controller,
          enabled: enabled,
          minLines: 1,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            hintText: announcement ? 'Announcement to your ride' : 'Message your ride',
            errorText: problem,
            errorMaxLines: 3,
            filled: true,
            fillColor: context.colors.surfaceMuted,
            border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.button)), borderSide: BorderSide.none),
            enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.button)), borderSide: BorderSide.none),
            contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          ),
        )),
        const SizedBox(width: Space.sm),
        IconButton.filled(onPressed: enabled ? onSend : null, tooltip: 'Send', icon: const Icon(Icons.send_rounded),
          style: IconButton.styleFrom(minimumSize: const Size(48, 48), backgroundColor: AppColors.brand, foregroundColor: Colors.white)),
      ]),
    ]),
  );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.error = false, this.action, this.onAction});
  final String text;
  final bool error;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, Space.sm),
    color: error ? context.colors.dangerBackground : context.colors.surfaceMuted,
    child: Row(children: [
      Expanded(child: Text(text, style: context.type.muted.copyWith(color: error ? context.colors.dangerText : context.colors.textMuted))),
      if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
    ]),
  ));
}

class _ReceiptSheet extends StatefulWidget {
  const _ReceiptSheet({required this.chat, required this.message});
  final RideChat chat;
  final ChatMessage message;

  @override
  State<_ReceiptSheet> createState() => _ReceiptSheetState();
}

class _ReceiptSheetState extends State<_ReceiptSheet> {
  ChatReceipts? _receipts;
  ApiException? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final chat = widget.chat;
      final receipts = await chat.api.chatReceipts(chat.communityId, chat.rideId, widget.message.id);
      if (mounted) setState(() => _receipts = receipts);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _receipts;
    return SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl), child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Acknowledgements', style: AppText.section),
        const SizedBox(height: Space.md),
        if (r == null && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading…'),
        if (_error != null) InlineState(kind: StateKind.error, title: 'Counts unavailable', message: _error!.message,
          actionLabel: 'Retry', onAction: _load),
        if (r != null) ...[
          Text(r.intended == 0 ? 'No other rider was on the ride when this was sent.'
              : 'Sent to ${r.intended} ${r.intended == 1 ? 'rider' : 'riders'}. ${r.delivered} of their apps confirmed delivery '
                'and ${r.read} reported it as read.', style: AppText.body),
          const SizedBox(height: Space.md),
          Text('These counts come from riders\' apps. They do not prove that someone saw or read the message.', style: context.type.muted),
        ],
      ])));
  }
}
