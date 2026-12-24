import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/common.dart';
import '../widgets/invite_sheets.dart';
import '../widgets/ride_art.dart';
import '../widgets/road_sign.dart';
import 'community_screen.dart';

enum _GroupsTab { mine, discover }

/// 05 · My Communities.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key, this.createRequests});

  /// Each change opens "Start a community" (from the Leaders-plan sheet on Home).
  final ValueListenable<int>? createRequests;

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  _GroupsTab _tab = _GroupsTab.mine;
  List<Community>? _communities;
  String? _cursor;
  ApiException? _error;
  bool _loading = true;
  bool _loadingMore = false;
  bool _searching = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.createRequests?.addListener(_create);
  }

  @override
  void dispose() {
    widget.createRequests?.removeListener(_create);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _communities == null && _error == null) _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final api = AuthScope.read(context).api;
    try {
      await api.bootstrap();
      final page = await api.communities();
      if (mounted) setState(() { _communities = page.items; _cursor = page.nextCursor; _loading = false; });
    } on ApiException catch (error) {
      if (mounted) setState(() { _error = error; _loading = false; });
    }
  }

  Future<void> _loadMore() async {
    if (_cursor == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await AuthScope.read(context).api.communities(after: _cursor);
      if (!mounted) return;
      final seen = {for (final c in _communities!) c.id};
      setState(() {
        _communities = [..._communities!, ...page.items.where((c) => !seen.contains(c.id))];
        _cursor = page.nextCursor;
      });
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _create() async {
    final created = await showModalBottomSheet<Community>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, showDragHandle: true,
      backgroundColor: context.colors.surface, builder: (_) => const _CreateCommunitySheet());
    if (created == null || !mounted) return;
    setState(() => _communities = [...?_communities?.where((c) => c.id != created.id), created]);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CommunityScreen(community: created, startCreating: true)));
  }

  /// "Join with a code" (ADR-079): adds the community the code belongs to and opens it.
  Future<void> _join() async {
    final joined = await showJoinSheet(context);
    if (joined == null || !mounted) return;
    final community = joined.community;
    final known = _communities?.where((c) => c.id == community.id).firstOrNull;
    if (known == null) setState(() => _communities = [...?_communities, community]);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(joined.alreadyMember
        ? 'You are already in ${community.name}.' : 'You joined ${community.name}.')));
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CommunityScreen(community: known ?? community)));
  }

  @override
  Widget build(BuildContext context) {
    final communities = _communities;
    final filter = _query.trim().toLowerCase();
    final visible = communities == null ? const <Community>[]
        : filter.isEmpty ? communities : communities.where((c) => c.name.toLowerCase().contains(filter)).toList();

    return PageBody(onRefresh: _load, children: [
      ScreenTitle('Groups', actions: [
        HeaderIcon(icon: _searching ? Icons.close : Icons.search, label: _searching ? 'Close search' : 'Search groups',
          onPressed: communities == null ? null : () => setState(() { _searching = !_searching; _query = ''; })),
        HeaderIcon(icon: Icons.group_add_outlined, label: 'Join with a code', onPressed: communities == null ? null : _join),
        HeaderIcon(icon: Icons.add, label: 'Create a community', onPressed: communities == null ? null : _create),
      ]),
      SegmentTabs<_GroupsTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab),
        options: const [(_GroupsTab.mine, 'My Communities'), (_GroupsTab.discover, 'Discover')]),
      if (_tab == _GroupsTab.discover) ...[
        // There is no community search yet (design page 18): say so, and offer the ways forward that do exist.
        const _DiscoverSoon(),
        FilledButton.icon(onPressed: communities == null ? null : _join, icon: const Icon(Icons.group_add_outlined),
          label: const Text('Join with a code')),
        OutlinedButton(onPressed: communities == null ? null : _create, style: GButtons.outlinedText(context,
          minimumSize: const Size.fromHeight(56)), child: const Text('Create a community')),
      ] else ...[
        if (_searching) TextField(autofocus: true, onChanged: (value) => setState(() => _query = value),
          decoration: const InputDecoration(hintText: 'Search your groups', prefixIcon: Icon(Icons.search))),
        if (_loading && communities == null) const InlineState(kind: StateKind.loading, title: 'Finding your communities…'),
        if (_error != null && communities == null)
          InlineState.forError(_error!, title: 'Groups could not be loaded', onRetry: _load),
        if (communities != null && communities.isEmpty)
          InlineState(icon: Icons.groups_outlined, title: 'Start your first community',
            message: 'Name your group to plan rides together. You will lead it.', actionLabel: 'Create', onAction: _create),
        if (communities != null && communities.isEmpty)
          OutlinedButton.icon(onPressed: _join, icon: const Icon(Icons.group_add_outlined), label: const Text('Have a code? Join a community'),
            style: GButtons.outlinedText(context, minimumSize: const Size.fromHeight(56))),
        if (visible.isNotEmpty) Column(children: [
          for (final community in visible) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: _CommunityRow(
            community: community, onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CommunityScreen(community: community))))),
        ]),
        if (filter.isNotEmpty && communities != null && visible.isEmpty) Text('No groups match “${_query.trim()}”.', style: context.type.muted),
        if (_cursor != null && filter.isEmpty) OutlinedButton(onPressed: _loadingMore ? null : _loadMore,
          child: Text(_loadingMore ? 'Loading…' : 'More groups')),
      ],
    ]);
  }
}

/// A community card (design page 16): its patch, name and member count, and the rider's role only where they lead.
class _CommunityRow extends StatelessWidget {
  const _CommunityRow({required this.community, required this.onTap});
  final Community community;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // "248 members" as in the design, or the rider's role when the count is not known.
    final detail = community.memberCount == null ? community.role.label : members(community.memberCount!);
    final leads = community.role.canManage;
    return Semantics(container: true, button: true, label: '${community.name}, $detail', excludeSemantics: true, child: Material(
      color: context.colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card), side: BorderSide(color: context.colors.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md),
        child: Row(children: [
          ClubPatch(id: community.id, size: 56),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(community.name, style: AppText.section.copyWith(fontSize: 22, height: 1.1), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(detail, style: context.type.muted.copyWith(fontSize: 12)),
          ])),
          const SizedBox(width: Space.sm),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (leads && community.memberCount != null) StatusChip(label: community.role.label),
            Icon(Icons.chevron_right, color: context.colors.iconMuted),
          ]),
        ]),
      )),
    ));
  }
}

class _CreateCommunitySheet extends StatefulWidget {
  const _CreateCommunitySheet();

  @override
  State<_CreateCommunitySheet> createState() => _CreateCommunitySheetState();
}

class _CreateCommunitySheetState extends State<_CreateCommunitySheet> {
  final _name = TextEditingController();
  // A failed creation keeps its key so a retry recovers the same community instead of duplicating it.
  String? _key;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty || name.characters.length > 100) {
      setState(() => _error = 'Use a name of up to 100 characters.');
      return;
    }
    final navigator = Navigator.of(context);
    final api = AuthScope.read(context).api;
    _key ??= newRequestKey();
    setState(() { _busy = true; _error = null; });
    try {
      final created = await api.createCommunity(name, _key!);
      navigator.pop(created);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.kind == ApiFailure.invalid) _key = null;
      setState(() { _busy = false; _error = error.kind == ApiFailure.invalid ? 'Use a name of up to 100 characters.' : error.message; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final failed = _key != null && _error != null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          // Every community gets its own patch from its id; until it exists, the sheet shows the first one.
          const ExcludeSemantics(child: ClubPatch(id: 'new', size: 56)),
          const SizedBox(width: Space.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: const Text('Start a community', style: AppText.section)),
            Text('Every community gets its own patch, kept for life. You will lead it.', style: context.type.muted),
          ])),
        ]),
        const SizedBox(height: Space.lg),
        TextField(controller: _name, autofocus: true, enabled: !_busy && _key == null, maxLength: 100,
          textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Community name', hintText: 'e.g. Weekend Riders'),
          onSubmitted: (_) => _submit()),
        if (failed) InlineState(kind: StateKind.error, icon: Icons.wifi_off_rounded, title: 'That did not go through.',
          message: '$_error Your name is kept, and retrying will not create it twice.')
        else if (_error != null) Text(_error!, style: context.type.muted.copyWith(color: context.colors.dangerText)),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Creating…' : _key != null ? 'Retry' : 'Create community')),
        if (failed) Padding(padding: const EdgeInsets.only(top: Space.sm), child: TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: context.colors.textMuted), child: const Text('Cancel'))),
      ]),
    );
  }
}

/// Discover is not built yet: the coast poster says so plainly (design page 18). The text sits on night at
/// [posterScrim] or darker at any text size, so white passes 4.5:1 over every colour of the art.
class _DiscoverSoon extends StatelessWidget {
  const _DiscoverSoon();

  @override
  Widget build(BuildContext context) {
    final scrim = AppColors.night.withValues(alpha: posterScrim);
    return Semantics(container: true, child: ClipRRect(
      borderRadius: BorderRadius.circular(Radii.card),
      child: Stack(children: [
        Positioned.fill(child: BrandArt(RideArt.poster('coast'), fit: BoxFit.cover)),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 220, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0.4, 1],
            colors: [AppColors.night.withValues(alpha: 0), scrim])))),
          DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [scrim, AppColors.night.withValues(alpha: 0.9)])),
            child: Padding(padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text('New roads are coming soon.',
                  style: AppText.display.copyWith(fontSize: 38, height: 1.05, color: Colors.white))),
                const SizedBox(height: Space.sm),
                Text('Until then, start a community of your own and plan its first ride.',
                  style: AppText.body.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
              ]))),
        ]),
      ])));
  }
}
