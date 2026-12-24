import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/invite_sheets.dart';
import '../widgets/member_avatar.dart';
import '../widgets/motion.dart';
import '../widgets/ride_art.dart';
import '../widgets/ride_row.dart';
import '../widgets/road_sign.dart';
import '../widgets/sheets.dart';
import 'create_ride_screen.dart';
import 'ride_screen.dart';

export '../widgets/ride_row.dart' show RideRow, RideStatusPill;

enum _CommunityTab { overview, members, rides, past }

/// 06 · Community Details. Opening it with a `rideId` goes straight on to that ride.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, required this.community, this.rideId, this.startCreating = false});
  final Community community;
  final String? rideId;
  final bool startCreating;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  _CommunityTab _tab = _CommunityTab.overview;
  CommunityRole? _role;
  List<Ride>? _rides;
  String? _ridesCursor;
  ApiException? _ridesError;
  List<RideHistoryEntry>? _history;
  RideStatistics? _stats;
  ApiException? _historyError;
  bool _loadingMore = false;
  List<Member>? _members;
  String? _membersCursor;
  ApiException? _membersError;
  bool _loadingMembers = false;
  late String? _description = widget.community.description;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
    if (widget.rideId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openRide(widget.rideId!));
    } else if (widget.startCreating && widget.community.role.canManage) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _createRide());
    }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    setState(() { _ridesError = null; _historyError = null; });
    await Future.wait([
      () async {
        try {
          final result = await api.rides(widget.community.id);
          if (mounted) setState(() { _role = result.role; _rides = result.rides.items; _ridesCursor = result.rides.nextCursor; });
        } on ApiException catch (error) {
          if (mounted) setState(() => _ridesError = error);
        }
      }(),
      () async {
        try {
          final history = await api.history(widget.community.id);
          final stats = await api.statistics(widget.community.id);
          if (mounted) setState(() { _history = history.items; _stats = stats; });
        } on ApiException catch (error) {
          if (mounted) setState(() => _historyError = error);
        }
      }(),
      _loadMembers(),
    ]);
  }

  /// The first page of members, or the next one with [more].
  Future<void> _loadMembers({bool more = false}) async {
    if (_loadingMembers || (more && _membersCursor == null)) return;
    final api = AuthScope.read(context).api;
    setState(() { _loadingMembers = true; _membersError = null; });
    try {
      if (api.appAccountId == null) await api.bootstrap();
      final page = await api.members(widget.community.id, after: more ? _membersCursor : null);
      if (!mounted) return;
      final seen = more ? {for (final m in _members!) m.accountId} : const <String>{};
      setState(() {
        _members = [if (more) ..._members!, ...page.items.where((m) => !seen.contains(m.accountId))];
        _membersCursor = page.nextCursor;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _membersError = error);
    } finally {
      if (mounted) setState(() => _loadingMembers = false);
    }
  }

  /// Leaders and Co-leaders share the community's invite code (ADR-079).
  Future<void> _invite() => showInviteSheet(context, community: widget.community);

  Future<void> _editDescription() async {
    final saved = await showModalBottomSheet<String?>(context: context, isScrollControlled: true, useSafeArea: true,
      sheetAnimationStyle: Motion.sheetFor(context),
      builder: (_) => _DescriptionSheet(communityId: widget.community.id, name: widget.community.name, initial: _description ?? ''));
    if (saved == null || !mounted) return;
    setState(() => _description = saved.isEmpty ? null : saved);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(saved.isEmpty ? 'Description removed.' : 'Description saved.')));
  }

  Future<void> _loadMore() async {
    if (_ridesCursor == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await AuthScope.read(context).api.rides(widget.community.id, after: _ridesCursor);
      if (!mounted) return;
      final seen = {for (final r in _rides!) r.id};
      setState(() { _rides = [..._rides!, ...result.rides.items.where((r) => !seen.contains(r.id))]; _ridesCursor = result.rides.nextCursor; });
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Community get _community => Community(id: widget.community.id, name: widget.community.name, role: _role ?? widget.community.role);

  Future<void> _openRide(String rideId) async {
    // Ride details are full screen (design 09 has no tab bar).
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => RideScreen(community: _community, rideId: rideId)));
    if (mounted) _load();
  }

  Future<void> _createRide() async {
    // Create Ride is full screen (design 08 has no tab bar).
    final created = await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<CreatedRide>(
      builder: (_) => CreateRideScreen(communities: [_community], initial: _community)));
    if (created != null && mounted) await _openRide(created.rideId);
  }

  @override
  Widget build(BuildContext context) {
    final role = _role ?? widget.community.role;
    final rides = _rides;
    final live = rides?.where((r) => r.state == RideState.active).toList() ?? <Ride>[];
    final planned = (rides?.where((r) => r.state == RideState.draft).toList() ?? <Ride>[])..sort((a, b) => a.instant.compareTo(b.instant));
    final upcoming = [...live, ...planned];

    final count = widget.community.memberCount;
    return Scaffold(body: RefreshIndicator(onRefresh: _load, child: ListView(padding: EdgeInsets.zero, children: [
      HeroHeader(seed: widget.community.id, height: 170, onBack: () => Navigator.of(context).pop(), menu: PopupMenuButton<String>(
        tooltip: 'More',
        icon: const Icon(Icons.more_vert, color: Colors.white),
        // The same dark glass disc as Back over the art (RoundIcon).
        style: IconButton.styleFrom(backgroundColor: AppColors.night.withValues(alpha: 0.55), minimumSize: const Size(44, 44)),
        onSelected: (value) => switch (value) { 'plan' => _createRide(), 'invite' => _invite(), 'describe' => _editDescription(), _ => _load() },
        itemBuilder: (_) => [
          if (role.canManage) const PopupMenuItem(value: 'plan', child: Text('Plan a ride')),
          if (role.canManage) const PopupMenuItem(value: 'invite', child: Text('Invite riders')),
          if (role.canManage) PopupMenuItem(value: 'describe', child: Text(_description == null ? 'Add a description' : 'Edit description')),
          const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
        ],
      )),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.lgPlus), child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // The patch overlaps the hero, as in design page 18.
          SizedBox(height: 40, child: OverflowBox(alignment: Alignment.bottomLeft, minWidth: 0, minHeight: 0, maxHeight: 84,
            child: ClubPatch(id: widget.community.id, name: widget.community.name, size: 76))),
          const SizedBox(height: Space.md),
          Semantics(header: true, child: Text(widget.community.name, style: AppText.name.copyWith(fontSize: 32), maxLines: 3,
            overflow: TextOverflow.ellipsis)),
          const SizedBox(height: Space.xs),
          Wrap(spacing: Space.sm, runSpacing: Space.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.people_outline, size: 16, color: context.colors.textMuted),
              const SizedBox(width: Space.xs),
              Text(count == null ? role.label : members(count), style: context.type.muted.copyWith(fontSize: 12)),
            ]),
            // A status label, not a disabled button (4.10).
            StatusChip(label: 'Joined', icon: Icons.check, semanticLabel: 'Joined. You are a ${role.label} of this community'),
          ]),
          const SizedBox(height: Space.md),
          Text(_description ?? (role.canManage
              ? 'You can plan rides here and start them when your group is ready.'
              : 'Rides your leaders plan show up here. Join a live ride to ride together.'), style: AppText.body.copyWith(fontSize: 14)),
          const SizedBox(height: Space.lg),
          role.canManage
              ? Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: _createRide, icon: const Icon(Icons.add), label: const Text('Plan Ride'))),
                  const SizedBox(width: Space.sm),
                  Expanded(child: OutlinedButton.icon(onPressed: _invite, icon: const Icon(Icons.group_add_outlined),
                    label: const Text('Invite riders'))),
                ])
              : OutlinedButton.icon(onPressed: () => setState(() => _tab = _CommunityTab.past), icon: const Icon(Icons.history),
                  label: const Text('My Rides')),
          const SizedBox(height: Space.lg),
          ChipTabs<_CommunityTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab), options: [
            (_CommunityTab.overview, 'Overview'),
            (_CommunityTab.members, count == null ? 'Members' : 'Members ($count)'),
            (_CommunityTab.rides, rides == null ? 'Rides' : 'Rides (${rides.length}${_ridesCursor != null ? '+' : ''})'),
            (_CommunityTab.past, 'Past'),
          ]),
          const SizedBox(height: Space.lg),
          ...switch (_tab) {
            _CommunityTab.overview => _overview(upcoming, role),
            _CommunityTab.members => _memberList(),
            _CommunityTab.rides => _rideList(role),
            _CommunityTab.past => _past(),
          },
          const SizedBox(height: Space.xxl),
        ]),
      ))),
    ])));
  }

  List<Widget> _rideStates() => [
    if (_rides == null && _ridesError == null) const InlineState(kind: StateKind.loading, title: 'Loading rides…'),
    if (_ridesError != null && _rides == null) InlineState.forError(_ridesError!, title: 'Rides could not be loaded', onRetry: _load),
  ];

  List<Widget> _overview(List<Ride> upcoming, CommunityRole role) {
    final rides = _rides;
    final activity = <({Ride ride, String text, DateTime at, IconData icon})>[
      for (final ride in rides ?? const <Ride>[]) ...[
        (ride: ride, icon: Icons.campaign_outlined, at: ride.createdAt,
          text: ride.scheduledFor != null ? 'New ride planned for ${rideWhen(ride.scheduledFor!)}.' : 'New ride planned to start right away.'),
        if (ride.startedAt != null) (ride: ride, icon: Icons.play_circle_outline, at: ride.startedAt!, text: 'The ride started. Open it to join.'),
        if (ride.endedAt != null) (ride: ride, icon: Icons.flag_outlined, at: ride.endedAt!, text: 'The ride finished.'),
      ],
    ]..sort((a, b) => b.at.compareTo(a.at));

    final finished = (rides?.where((r) => r.state == RideState.completed).toList() ?? <Ride>[])
      ..sort((a, b) => (b.endedAt ?? b.instant).compareTo(a.endedAt ?? a.instant));
    final next = [...upcoming, ...finished].take(3).toList();
    return [
      SubHeading('Next out', trailing: (rides?.length ?? 0) > next.length
          ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.rides)) : null),
      const SizedBox(height: Space.xs),
      ..._rideStates(),
      for (final (index, ride) in next.indexed) RideRow(ride: ride, index: index, onTap: () => _openRide(ride.id), divider: ride != next.last),
      if (rides != null && upcoming.isEmpty) Padding(padding: EdgeInsets.only(top: next.isEmpty ? 0 : Space.md), child: InlineState(icon: Icons.calendar_today_outlined, title: 'No rides planned',
        message: role.canManage ? 'Plan the next ride for your group.' : 'Your leaders have not planned a ride yet.',
        actionLabel: role.canManage ? 'Plan' : null, onAction: _createRide)),
      const SizedBox(height: Space.xl),
      SubHeading('Ride Activity', trailing: activity.length > 3 ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.rides)) : null),
      const SizedBox(height: Space.md),
      if (rides != null && activity.isEmpty) const InlineState(icon: Icons.campaign_outlined, title: 'Nothing yet',
        message: 'New, started and finished rides show up here.'),
      for (final item in activity.take(3)) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: OutlineCard(
        onTap: () => _openRide(item.ride.id),
        semanticLabel: '${item.ride.title}, ${shortDate(item.at)}, ${item.text}',
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: context.colors.accentSoft, borderRadius: BorderRadius.circular(Radii.field)),
            child: Icon(item.icon, color: AppColors.brand)),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.ride.title, style: AppText.title),
            Text('${shortDate(item.at)} · ${timeAgo(item.at)}', style: context.type.caption.copyWith(fontWeight: FontWeight.w400)),
            const SizedBox(height: Space.xs),
            Text(item.text, style: context.type.muted.copyWith(color: context.colors.text)),
          ])),
        ]),
      )),
    ];
  }

  List<Widget> _rideList(CommunityRole role) {
    final rides = _rides;
    return [
      ..._rideStates(),
      if (rides != null && rides.isEmpty) InlineState(icon: Icons.calendar_today_outlined, title: 'No rides yet',
        message: role.canManage ? 'Plan the first ride for your group.' : 'Your leaders have not planned a ride yet.'),
      for (final (index, ride) in (rides ?? const <Ride>[]).indexed) RideRow(ride: ride, index: index, onTap: () => _openRide(ride.id)),
      if (_ridesCursor != null) const SizedBox(height: Space.md),
      if (_ridesCursor != null) OutlinedButton(onPressed: _loadingMore ? null : _loadMore, child: Text(_loadingMore ? 'Loading…' : 'More rides')),
    ];
  }

  List<Widget> _memberList() {
    final members = _members;
    final me = AuthScope.read(context).api.appAccountId;
    return [
      if (members == null && _membersError == null) const InlineState(kind: StateKind.loading, title: 'Loading members…'),
      if (_membersError != null && members == null)
        InlineState.forError(_membersError!, title: 'Members could not be loaded', onRetry: _loadMembers),
      for (final member in members ?? const <Member>[])
        MemberRow(communityId: widget.community.id, member: member, you: member.accountId == me),
      // A leader alone in their community is shown how riders get in.
      if (members != null && members.length <= 1 && (_role ?? widget.community.role).canManage) Padding(
        padding: const EdgeInsets.only(top: Space.md), child: InlineState(icon: Icons.group_add_outlined, title: 'Bring your riders in',
          message: 'Share an invite code. Riders who enter it join as Members.', actionLabel: 'Invite', onAction: _invite)),
      if (_membersError != null && members != null) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text(_membersError!.message, style: context.type.muted.copyWith(color: context.colors.dangerText))),
      if (_membersCursor != null) Padding(padding: const EdgeInsets.only(top: Space.md), child: OutlinedButton(
        onPressed: _loadingMembers ? null : () => _loadMembers(more: true),
        child: Text(_loadingMembers ? 'Loading…' : 'More members'))),
      if (members != null) Padding(padding: const EdgeInsets.only(top: Space.md), child: Text(
        'Names and pictures come from each rider\'s own profile and are shown only to members of this community.',
        style: context.type.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4))),
    ];
  }

  List<Widget> _past() {
    final history = _history;
    final stats = _stats;
    return [
      if (history == null && _historyError == null) const InlineState(kind: StateKind.loading, title: 'Loading your past rides…'),
      if (_historyError != null && history == null)
        InlineState.forError(_historyError!, title: 'Past rides could not be loaded', onRetry: _load),
      if (stats != null) OutlineCard(padding: const EdgeInsets.symmetric(vertical: Space.lg), child: IntrinsicHeight(child: Row(children: [
        _Stat(value: '${stats.completedRides}', label: stats.completedRides == 1 ? 'Ride' : 'Rides'),
        VerticalDivider(width: 1, color: context.colors.border),
        _Stat(value: duration(stats.totalDurationSeconds), label: 'Riding time'),
      ]))),
      if (stats != null) const SizedBox(height: Space.lg),
      if (history != null && history.isEmpty) const InlineState(icon: Icons.history, title: 'No past rides yet',
        message: 'Rides you join here show up once they finish.'),
      for (final (index, entry) in (history ?? const <RideHistoryEntry>[]).indexed) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlineCard(
        onTap: () => _openRide(entry.ride.id),
        semanticLabel: 'Completed ${entry.ride.title}, ${rideWhen(entry.ride.endedAt!)}, ${duration(entry.durationSeconds)}'
            '${entry.distanceMeters == null ? '' : ', ${km(entry.distanceMeters! / 1000)}'}',
        child: Row(children: [
          RidePlate(ride: entry.ride, size: 48, listIndex: index),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.ride.title, style: AppText.section.copyWith(fontSize: 20, height: 1.1)),
            Text(rideWhen(entry.ride.endedAt!), style: context.type.muted),
            Text([duration(entry.durationSeconds), if (entry.distanceMeters != null) km(entry.distanceMeters! / 1000),
              '${entry.breakpointCount} ${entry.breakpointCount == 1 ? 'breakpoint' : 'breakpoints'}'].join(' · '),
              style: context.type.muted),
          ])),
          Icon(Icons.chevron_right, color: context.colors.iconMuted),
        ]),
      )),
      if (history != null && history.isNotEmpty) Text('Only rides you joined are listed here.', style: context.type.caption),
    ];
  }
}

class _ViewAll extends StatelessWidget {
  const _ViewAll({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(onPressed: onTap, child: const Text('View All'));
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [
    Text(value, style: AppText.figure.copyWith(fontSize: 28)),
    Text(label, style: context.type.muted),
  ]));
}

/// Writes the community description (design page 22). Pops with the saved text, '' when it was cleared, or null when
/// nothing was saved.
class _DescriptionSheet extends StatefulWidget {
  const _DescriptionSheet({required this.communityId, required this.name, required this.initial});
  final String communityId;
  final String name;
  final String initial;

  @override
  State<_DescriptionSheet> createState() => _DescriptionSheetState();
}

class _DescriptionSheetState extends State<_DescriptionSheet> {
  late final _text = TextEditingController(text: widget.initial);
  bool _saving = false;
  String? _error;

  static const maxLength = 300;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Saves [text]; an empty description removes it, as the server allows.
  Future<void> _save(String text) async {
    setState(() { _saving = true; _error = null; });
    try {
      final saved = await AuthScope.read(context).api.setCommunityDescription(widget.communityId, text);
      if (mounted) Navigator.of(context).pop(saved ?? '');
    } on ApiException catch (error) {
      if (mounted) setState(() { _saving = false; _error = error.message; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final length = _text.text.trim().characters.length;
    final tooLong = length > maxLength;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SheetBody(children: [
        const SizedBox(height: Space.xl),
        SheetTitle('About ${widget.name}'),
        const SizedBox(height: Space.lg),
        Text('Description', style: AppText.label.copyWith(color: c.text)),
        const SizedBox(height: Space.sm),
        TextField(controller: _text, autofocus: true, minLines: 4, maxLines: 6, enabled: !_saving,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: 'What is this community about?', errorText: _error)),
        const SizedBox(height: Space.sm),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text('Every member can see this', style: context.type.caption)),
          const SizedBox(width: Space.md),
          // The limit stays in view; past it, the count turns red and Save waits.
          Semantics(liveRegion: tooLong, label: '$length of $maxLength characters${tooLong ? ', too long' : ''}',
            excludeSemantics: true, child: Text('$length of $maxLength',
              style: context.type.caption.copyWith(color: tooLong ? c.dangerText : c.text, fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _saving || tooLong ? null : () => _save(_text.text), child: Text(_saving ? 'Saving…' : 'Save')),
        if (widget.initial.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          FilledButton(onPressed: _saving ? null : () => _save(''), style: GButtons.danger(context),
            child: const Text('Remove description')),
        ],
      ]),
    );
  }
}
