import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'ride_screen.dart';

enum _CommunityTab { overview, rides, past }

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
    ]);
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
    final id = await showModalBottomSheet<String>(context: context, useRootNavigator: true, isScrollControlled: true, showDragHandle: true,
      backgroundColor: AppColors.surface, builder: (_) => CreateRideSheet(community: _community));
    if (id != null && mounted) await _openRide(id);
  }

  @override
  Widget build(BuildContext context) {
    final role = _role ?? widget.community.role;
    final rides = _rides;
    final live = rides?.where((r) => r.state == RideState.active).toList() ?? <Ride>[];
    final planned = (rides?.where((r) => r.state == RideState.draft).toList() ?? <Ride>[])..sort((a, b) => a.instant.compareTo(b.instant));
    final upcoming = [...live, ...planned];

    return Scaffold(body: RefreshIndicator(onRefresh: _load, child: ListView(padding: EdgeInsets.zero, children: [
      HeroHeader(seed: widget.community.id, height: 200, onBack: () => Navigator.of(context).pop(), menu: PopupMenuButton<String>(
        tooltip: 'More',
        icon: const Icon(Icons.more_vert, color: AppColors.text),
        style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.85), minimumSize: const Size(48, 48)),
        onSelected: (value) => value == 'plan' ? _createRide() : _load(),
        itemBuilder: (_) => [
          if (role.canManage) const PopupMenuItem(value: 'plan', child: Text('Plan a ride')),
          const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
        ],
      )),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xl), child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 92, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Transform.translate(offset: const Offset(0, -40), child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.xl + 5)),
              child: Artwork(seed: widget.community.id, width: 92, height: 92, radius: Radii.xl),
            )),
            const SizedBox(width: Space.lg),
            Expanded(child: Padding(padding: const EdgeInsets.only(top: Space.md), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(widget.community.name, style: AppText.section.copyWith(fontSize: 24, fontWeight: FontWeight.w800),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(height: 2),
                Text('Private community · ${role.label}', style: AppText.muted),
              ]))),
          ])),
          Text(role.canManage
              ? 'You can plan rides here and start them when your group is ready.'
              : 'Rides your leaders plan show up here. Join a live ride to ride together.', style: AppText.body.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: Space.lg),
          Row(children: [
            Expanded(child: Semantics(label: 'You are a ${role.label} of this community', excludeSemantics: true, child: OutlinedButton.icon(
              onPressed: null, style: OutlinedButton.styleFrom(disabledForegroundColor: AppColors.text),
              icon: const Icon(Icons.check, color: AppColors.brand), label: const Text('Joined')))),
            const SizedBox(width: Space.lg),
            Expanded(child: role.canManage
                ? OutlinedButton.icon(onPressed: _createRide, icon: const Icon(Icons.add), label: const Text('Plan Ride'))
                : OutlinedButton.icon(onPressed: () => setState(() => _tab = _CommunityTab.past), icon: const Icon(Icons.history),
                    label: const Text('My Rides'))),
          ]),
          const SizedBox(height: Space.xl),
          ChipTabs<_CommunityTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab), options: [
            (_CommunityTab.overview, 'Overview'),
            (_CommunityTab.rides, rides == null ? 'Rides' : 'Rides (${rides.length}${_ridesCursor != null ? '+' : ''})'),
            (_CommunityTab.past, 'Past'),
          ]),
          const Padding(padding: EdgeInsets.symmetric(vertical: Space.lg), child: Divider(height: 1, color: AppColors.border)),
          ...switch (_tab) {
            _CommunityTab.overview => _overview(upcoming, role),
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
    if (_ridesError != null && _rides == null)
      InlineState(kind: StateKind.error, title: 'Rides could not be loaded', message: _ridesError!.message, actionLabel: 'Retry', onAction: _load),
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

    return [
      SubHeading('Up Next', trailing: upcoming.length > 1 ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.rides)) : null),
      const SizedBox(height: Space.md),
      ..._rideStates(),
      if (upcoming.isNotEmpty) RideRow(ride: upcoming.first, onTap: () => _openRide(upcoming.first.id)),
      if (rides != null && upcoming.isEmpty) InlineState(icon: Icons.calendar_today_outlined, title: 'No rides planned',
        message: role.canManage ? 'Plan the next ride for your group.' : 'Your leaders have not planned a ride yet.',
        actionLabel: role.canManage ? 'Plan' : null, onAction: _createRide),
      const SizedBox(height: Space.xl),
      SubHeading('Ride Activity', trailing: activity.length > 3 ? _ViewAll(onTap: () => setState(() => _tab = _CommunityTab.rides)) : null),
      const SizedBox(height: Space.md),
      if (rides != null && activity.isEmpty) const InlineState(icon: Icons.campaign_outlined, title: 'Nothing yet',
        message: 'New, started and finished rides show up here.'),
      for (final item in activity.take(3)) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlineCard(
        onTap: () => _openRide(item.ride.id),
        semanticLabel: '${item.ride.title}, ${shortDate(item.at)}, ${item.text}',
        padding: const EdgeInsets.all(Space.lg),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
            child: Icon(item.icon, color: AppColors.brand)),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.ride.title, style: AppText.title),
            Text('${shortDate(item.at)} · ${timeAgo(item.at)}', style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
            const SizedBox(height: Space.xs),
            Text(item.text, style: AppText.muted.copyWith(color: AppColors.text)),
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
      for (final ride in rides ?? const <Ride>[]) Padding(padding: const EdgeInsets.only(bottom: Space.md),
        child: RideRow(ride: ride, onTap: () => _openRide(ride.id))),
      if (_ridesCursor != null) OutlinedButton(onPressed: _loadingMore ? null : _loadMore, child: Text(_loadingMore ? 'Loading…' : 'More rides')),
    ];
  }

  List<Widget> _past() {
    final history = _history;
    final stats = _stats;
    return [
      if (history == null && _historyError == null) const InlineState(kind: StateKind.loading, title: 'Loading your past rides…'),
      if (_historyError != null && history == null) InlineState(kind: StateKind.error, title: 'Past rides could not be loaded',
        message: _historyError!.message, actionLabel: 'Retry', onAction: _load),
      if (stats != null) OutlineCard(padding: const EdgeInsets.symmetric(vertical: Space.lg), child: IntrinsicHeight(child: Row(children: [
        _Stat(value: '${stats.completedRides}', label: stats.completedRides == 1 ? 'Ride' : 'Rides'),
        const VerticalDivider(width: 1, color: AppColors.border),
        _Stat(value: duration(stats.totalDurationSeconds), label: 'Riding time'),
      ]))),
      if (stats != null) const SizedBox(height: Space.lg),
      if (history != null && history.isEmpty) const InlineState(icon: Icons.history, title: 'No past rides yet',
        message: 'Rides you join here show up once they finish.'),
      for (final entry in history ?? const <RideHistoryEntry>[]) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlineCard(
        onTap: () => _openRide(entry.ride.id),
        semanticLabel: 'Completed ${entry.ride.title}, ${rideWhen(entry.ride.endedAt!)}, ${duration(entry.durationSeconds)}',
        child: Row(children: [
          Artwork(seed: entry.ride.id, ride: true, width: 64, height: 64),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.ride.title, style: AppText.title),
            Text(rideWhen(entry.ride.endedAt!), style: AppText.muted),
            Text('${duration(entry.durationSeconds)} · ${entry.breakpointCount} ${entry.breakpointCount == 1 ? 'breakpoint' : 'breakpoints'}',
              style: AppText.muted),
          ])),
          const Icon(Icons.chevron_right, color: AppColors.iconMuted),
        ]),
      )),
      if (history != null && history.isNotEmpty) const Text('Only rides you joined are listed here.', style: AppText.caption),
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
    Text(value, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.text)),
    Text(label, style: AppText.muted),
  ]));
}

class RideRow extends StatelessWidget {
  const RideRow({super.key, required this.ride, required this.onTap});
  final Ride ride;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlineCard(onTap: onTap, semanticLabel: '${ride.title}, ${rideWhen(ride.instant)}', child: Row(children: [
    Artwork(seed: ride.id, ride: true, width: 72, height: 72),
    const SizedBox(width: Space.lg),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(ride.title, style: AppText.title),
      Text(rideWhen(ride.instant), style: AppText.muted),
      const SizedBox(height: Space.xs),
      RideStatusPill(ride: ride),
    ])),
    const Icon(Icons.chevron_right, color: AppColors.iconMuted),
  ]));
}

class RideStatusPill extends StatelessWidget {
  const RideStatusPill({super.key, required this.ride});
  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = switch (ride.state) {
      RideState.active => (ride.joined ? 'Live · Joined' : 'Live', AppColors.successText, AppColors.successBackground),
      RideState.draft => ('Planned', AppColors.brand, AppColors.accentSoft),
      RideState.completed => ('Completed', AppColors.textMuted, AppColors.surfaceMuted),
    };
    return Container(padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: TextStyle(fontFamily: 'Montserrat', fontSize: 12, fontWeight: FontWeight.w700, color: fg)));
  }
}

/// Quick ride creation (start now or scheduled). Route planning (design 08) replaces this in the next step.
class CreateRideSheet extends StatefulWidget {
  const CreateRideSheet({super.key, required this.community});
  final Community community;

  @override
  State<CreateRideSheet> createState() => _CreateRideSheetState();
}

class _CreateRideSheetState extends State<CreateRideSheet> {
  bool _scheduled = false;
  DateTime? _when;
  String? _key;
  bool _busy = false;
  String? _error;

  Future<void> _pick() async {
    final now = DateTime.now();
    final date = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)), initialDate: _when ?? now);
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when ?? now.add(const Duration(hours: 1))));
    if (time == null) return;
    setState(() => _when = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _submit() async {
    if (_scheduled && (_when == null || !_when!.isAfter(DateTime.now()))) {
      setState(() => _error = 'Choose a date and time in the future.');
      return;
    }
    final navigator = Navigator.of(context);
    final api = AuthScope.read(context).api;
    _key ??= newRequestKey();
    setState(() { _busy = true; _error = null; });
    try {
      final id = await api.createRide(widget.community.id, _scheduled ? _when : null, _key!);
      navigator.pop(id);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.kind == ApiFailure.invalid) _key = null;
      setState(() { _busy = false; _error = error.kind == ApiFailure.invalid ? 'Choose a date and time in the future.' : error.message; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('Create Ride', style: AppText.section)),
        const SizedBox(height: Space.xs),
        Text('In ${widget.community.name}', style: AppText.muted),
        const SizedBox(height: Space.lg),
        SegmentTabs<bool>(value: _scheduled, onChanged: _key != null || _busy ? (_) {} : (value) => setState(() => _scheduled = value),
          options: const [(false, 'Start now'), (true, 'Schedule')]),
        if (_scheduled) ...[
          const SizedBox(height: Space.md),
          OutlinedButton.icon(onPressed: _busy || _key != null ? null : _pick, icon: const Icon(Icons.calendar_today_outlined),
            label: Text(_when == null ? 'Choose date & time' : rideWhen(_when!))),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: Space.md),
          child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText))),
        const SizedBox(height: Space.xl),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Creating…' : _key != null ? 'Retry' : 'Create Ride')),
      ]),
    );
  }
}
