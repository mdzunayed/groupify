import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'community_screen.dart';
import 'invitations.dart';

enum _GroupsTab { mine, discover }

/// 05 · My Communities.
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  _GroupsTab _tab = _GroupsTab.mine;
  final _discover = GlobalKey<_DiscoverTabState>();
  List<Community>? _communities;
  String? _cursor;
  ApiException? _error;
  bool _loading = true;
  bool _loadingMore = false;
  bool _searching = false;
  String _query = '';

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
    final created = await showModalBottomSheet<Community>(context: context, isScrollControlled: true, showDragHandle: true,
      backgroundColor: AppColors.surface, builder: (_) => const _CreateCommunitySheet());
    if (created == null || !mounted) return;
    setState(() => _communities = [...?_communities?.where((c) => c.id != created.id), created]);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CommunityScreen(community: created, startCreating: true)));
  }

  Future<void> _joinWithCode() async {
    final joined = await joinWithCode(context);
    if (joined != null && mounted) await _joined(joined);
  }

  /// Opens a community; leaving it there takes it off this list.
  Future<void> _open(Community community) async {
    final left = await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => CommunityScreen(community: community)));
    if (left == true && mounted) setState(() => _communities = _communities?.where((c) => c.id != community.id).toList());
  }

  /// After joining from Discover: the community joins the rider's list and opens, as in design 06.
  Future<void> _joined(Community community) async {
    setState(() {
      _communities = [community, ...?_communities?.where((c) => c.id != community.id)];
      _tab = _GroupsTab.mine;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You joined ${community.name}.')));
    await _open(community);
  }

  @override
  Widget build(BuildContext context) {
    final communities = _communities;
    final filter = _query.trim().toLowerCase();
    final visible = communities == null ? const <Community>[]
        : filter.isEmpty ? communities : communities.where((c) => c.name.toLowerCase().contains(filter)).toList();

    return PageBody(onRefresh: () async => _tab == _GroupsTab.discover ? _discover.currentState?.reload() : _load(), children: [
      ScreenTitle('Groups', actions: [
        if (_tab == _GroupsTab.mine) HeaderIcon(icon: _searching ? Icons.close : Icons.search, label: _searching ? 'Close search' : 'Search groups',
          onPressed: communities == null ? null : () => setState(() { _searching = !_searching; _query = ''; })),
        HeaderIcon(icon: Icons.vpn_key_outlined, label: 'Join with an invite code', onPressed: _joinWithCode),
        HeaderIcon(icon: Icons.add, label: 'Create a community', onPressed: communities == null ? null : _create),
      ]),
      SegmentTabs<_GroupsTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab),
        options: const [(_GroupsTab.mine, 'My Communities'), (_GroupsTab.discover, 'Discover')]),
      if (_tab == _GroupsTab.discover)
        _DiscoverTab(key: _discover, onJoined: _joined)
      else ...[
        if (_searching) TextField(autofocus: true, onChanged: (value) => setState(() => _query = value),
          decoration: const InputDecoration(hintText: 'Search your groups', prefixIcon: Icon(Icons.search))),
        if (_loading && communities == null) const InlineState(kind: StateKind.loading, title: 'Finding your communities…'),
        if (_error != null && communities == null)
          InlineState(kind: StateKind.error, title: 'Groups could not be loaded', message: _error!.message, actionLabel: 'Retry', onAction: _load),
        if (communities != null && communities.isEmpty)
          InlineState(icon: Icons.groups_outlined, title: 'Start your first community',
            message: 'Name your group to plan rides together. You will lead it.', actionLabel: 'Create', onAction: _create),
        if (visible.isNotEmpty) Column(children: [
          for (final community in visible) _CommunityRow(community: community, onTap: () => _open(community)),
        ]),
        if (filter.isNotEmpty && communities != null && visible.isEmpty) Text('No groups match “${_query.trim()}”.', style: AppText.muted),
        if (_cursor != null && filter.isEmpty) OutlinedButton(onPressed: _loadingMore ? null : _loadMore,
          child: Text(_loadingMore ? 'Loading…' : 'More groups')),
      ],
    ]);
  }
}

class _CommunityRow extends StatelessWidget {
  const _CommunityRow({required this.community, required this.onTap});
  final Community community;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // "248 members" as in the design, or the rider's role when the count is not known.
    final detail = community.memberCount == null ? community.role.label : members(community.memberCount!);
    return Semantics(button: true, label: '${community.name}, $detail', excludeSemantics: true, child: InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
        child: Row(children: [
          Artwork(seed: community.id, width: 64, height: 64),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(community.name, style: AppText.title.copyWith(fontSize: 18), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: Space.xs),
            Text(detail, style: AppText.muted),
          ])),
          const Icon(Icons.chevron_right, color: AppColors.iconMuted),
        ]),
      ),
    ));
  }
}

/// Discover (ADR-083): public communities the rider is not in yet, searched by name on the server, 50 to a page.
class _DiscoverTab extends StatefulWidget {
  const _DiscoverTab({super.key, required this.onJoined});
  final Future<void> Function(Community community) onJoined;

  @override
  State<_DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<_DiscoverTab> {
  List<DiscoveredCommunity>? _found;
  String? _cursor;
  ApiException? _error;
  bool _loadingMore = false;
  String? _joining;
  String _search = '';
  Timer? _debounce;
  // Only the newest search may fill the list, so a slow earlier answer cannot replace a later one.
  int _request = 0;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> reload() async {
    final request = ++_request;
    final api = AuthScope.read(context).api;
    setState(() { _error = null; _found = null; _cursor = null; });
    try {
      final page = await api.discoverCommunities(search: _search);
      if (mounted && request == _request) setState(() { _found = page.items; _cursor = page.nextCursor; });
    } on ApiException catch (error) {
      if (mounted && request == _request) setState(() => _error = error);
    }
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || value.trim() == _search) return;
      _search = value.trim();
      reload();
    });
  }

  Future<void> _loadMore() async {
    if (_cursor == null || _loadingMore) return;
    final request = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await AuthScope.read(context).api.discoverCommunities(search: _search, after: _cursor);
      if (!mounted || request != _request) return;
      final seen = {for (final c in _found!) c.id};
      setState(() { _found = [..._found!, ...page.items.where((c) => !seen.contains(c.id))]; _cursor = page.nextCursor; });
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _join(DiscoveredCommunity community) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('Join ${community.name}?'),
      content: const Text('You join as a Member. Its members will see your name and picture, and you will see its rides, '
          'announcements and members.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Join')),
      ]));
    if (confirmed != true || !mounted) return;
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _joining = community.id);
    try {
      final joined = await api.joinCommunity(community.id);
      if (!mounted) return;
      setState(() => _found = _found?.where((c) => c.id != community.id).toList());
      await widget.onJoined(joined);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.kind == ApiFailure.notFound) {
        // Its Leader made it private, or it closed, since the list was loaded.
        setState(() => _found = _found?.where((c) => c.id != community.id).toList());
        messenger.showSnackBar(SnackBar(content: Text('${community.name} is no longer open to join.')));
      } else {
        messenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _joining = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: Space.lg, children: [
      TextField(onChanged: _searchChanged, textInputAction: TextInputAction.search,
        onSubmitted: (value) { _debounce?.cancel(); _search = value.trim(); reload(); },
        decoration: const InputDecoration(hintText: 'Search public communities', prefixIcon: Icon(Icons.search))),
      if (found == null && _error == null) const InlineState(kind: StateKind.loading, title: 'Finding public communities…'),
      if (_error != null)
        InlineState(kind: StateKind.error, title: 'Public communities could not be loaded', message: _error!.message,
          actionLabel: 'Retry', onAction: reload),
      if (found != null && found.isEmpty && _search.isEmpty)
        const InlineState(icon: Icons.travel_explore, title: 'No public communities yet',
          message: 'When a leader makes their community public, you can find and join it here.'),
      if (found != null && found.isEmpty && _search.isNotEmpty) Text('No public communities match “$_search”.', style: AppText.muted),
      if (found != null && found.isNotEmpty) Column(children: [
        for (final community in found)
          _DiscoverRow(community: community, joining: _joining == community.id, onJoin: _joining == null ? () => _join(community) : null),
      ]),
      if (_cursor != null && found != null) OutlinedButton(onPressed: _loadingMore ? null : _loadMore,
        child: Text(_loadingMore ? 'Loading…' : 'More communities')),
    ]);
  }
}

class _DiscoverRow extends StatelessWidget {
  const _DiscoverRow({required this.community, required this.joining, required this.onJoin});
  final DiscoveredCommunity community;
  final bool joining;
  final VoidCallback? onJoin;

  @override
  Widget build(BuildContext context) {
    final description = community.description;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(children: [
        Artwork(seed: community.id, width: 64, height: 64),
        const SizedBox(width: Space.lg),
        Expanded(child: MergeSemantics(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(community.name, style: AppText.title.copyWith(fontSize: 18), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: Space.xs),
          Text('Public · ${members(community.memberCount)}', style: AppText.muted),
          if (description != null) Padding(padding: const EdgeInsets.only(top: Space.xs),
            child: Text(description, style: AppText.caption.copyWith(fontWeight: FontWeight.w400, height: 1.4), maxLines: 2,
              overflow: TextOverflow.ellipsis)),
        ]))),
        const SizedBox(width: Space.md),
        FilledButton(onPressed: onJoin, style: FilledButton.styleFrom(minimumSize: const Size(72, 48)),
          child: Semantics(label: 'Join ${community.name}', excludeSemantics: true, child: Text(joining ? 'Joining…' : 'Join'))),
      ]),
    );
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
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('New community', style: AppText.section)),
        const SizedBox(height: Space.xs),
        const Text('Give your group a name to start planning rides together. You will lead it.', style: AppText.muted),
        const SizedBox(height: Space.lg),
        TextField(controller: _name, autofocus: true, enabled: !_busy && _key == null, maxLength: 100,
          textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Community name', hintText: 'e.g. Weekend Riders'),
          onSubmitted: (_) => _submit()),
        if (_error != null) Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Creating…' : _key != null ? 'Retry' : 'Create community')),
      ]),
    );
  }
}
