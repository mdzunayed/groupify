import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/overview.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'ride_screen.dart';
import 'shell.dart';

enum RidesFilter { upcoming, mine, past }

/// 07 · Rides: Upcoming / My Rides / Past across the rider's communities.
class RidesScreen extends StatefulWidget {
  const RidesScreen({super.key, this.initialFilter = RidesFilter.upcoming});
  final RidesFilter initialFilter;

  @override
  State<RidesScreen> createState() => _RidesScreenState();
}

class _RidesScreenState extends State<RidesScreen> {
  late RidesFilter _filter = widget.initialFilter;
  RiderOverview? _overview;
  ApiException? _error;
  bool _loading = true;
  bool _searching = false;
  bool _loadingMore = false;
  ApiException? _moreError;
  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _overview == null && _error == null) _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; _moreError = null; });
    try {
      final overview = await loadOverview(AuthScope.read(context).api, history: true);
      if (mounted) setState(() { _overview = overview; _loading = false; });
    } on ApiException catch (error) {
      if (mounted) setState(() { _error = error; _loading = false; });
    }
  }

  /// Adds the next page of the open list: past rides for Past, live and planned rides for the others.
  Future<void> _loadMore() async {
    final overview = _overview;
    final past = _filter == RidesFilter.past;
    final cursor = past ? overview?.historyCursor : overview?.ridesCursor;
    if (overview == null || cursor == null || _loadingMore) return;
    setState(() { _loadingMore = true; _moreError = null; });
    try {
      final api = AuthScope.read(context).api;
      final next = past ? overview.withMoreHistory(await api.myHistory(after: cursor))
          : overview.withMoreRides(await api.myRides(after: cursor));
      // A refresh while the page loaded has already replaced the list; this page belongs to the old one.
      if (mounted) setState(() { if (identical(_overview, overview)) _overview = next; _loadingMore = false; });
    } on ApiException catch (error) {
      if (mounted) setState(() { _moreError = error; _loadingMore = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final cards = <({Ride ride, Community community, String when, String detail})>[
      if (overview != null && _filter == RidesFilter.upcoming)
        for (final r in overview.upcoming) (ride: r.ride, community: r.community, when: rideWhen(r.ride.instant), detail: r.community.name),
      if (overview != null && _filter == RidesFilter.mine)
        for (final r in overview.upcoming.where((r) => r.ride.yours))
          (ride: r.ride, community: r.community, when: rideWhen(r.ride.instant), detail: r.community.name),
      if (overview != null && _filter == RidesFilter.past)
        // A finished ride's day, how long it took and, when it was recorded, how far the rider went (ADR-077).
        for (final h in overview.history) (ride: h.entry.ride, community: h.community,
          when: [shortDate(h.entry.ride.endedAt ?? h.entry.ride.instant), duration(h.entry.durationSeconds),
            if (h.entry.distanceMeters != null) km(h.entry.distanceMeters! / 1000)].join(' · '),
          detail: h.community.name),
    ];
    final filter = _query.trim().toLowerCase();
    final visible = filter.isEmpty ? cards
        : cards.where((c) => '${c.ride.title} ${c.community.name}'.toLowerCase().contains(filter)).toList();
    final empty = switch (_filter) {
      RidesFilter.upcoming => ('No upcoming rides', 'Rides planned in your communities will show up here.'),
      RidesFilter.mine => ('No rides of yours yet', "Say you're going to a planned ride, or join a live one, and it will show up here."),
      RidesFilter.past => ('No past rides yet', 'Rides you finish will show up here.'),
    };

    return PageBody(onRefresh: _load, children: [
      ScreenTitle('Rides', actions: [
        HeaderIcon(icon: _searching ? Icons.close : Icons.search, label: _searching ? 'Close search' : 'Search rides',
          onPressed: () => setState(() { _searching = !_searching; _query = ''; })),
      ]),
      SegmentTabs<RidesFilter>(value: _filter, onChanged: (value) => setState(() => _filter = value), options: const [
        (RidesFilter.upcoming, 'Upcoming'), (RidesFilter.mine, 'My Rides'), (RidesFilter.past, 'Past'),
      ]),
      if (_searching) TextField(autofocus: true, onChanged: (value) => setState(() => _query = value),
        decoration: const InputDecoration(hintText: 'Search by ride or community', prefixIcon: Icon(Icons.search))),
      if (_loading && overview == null) const InlineState(kind: StateKind.loading, title: 'Loading your rides…'),
      if (_error != null && overview == null)
        InlineState(kind: StateKind.error, title: 'Rides could not be loaded', message: _error!.message, actionLabel: 'Retry', onAction: _load),
      for (final card in visible) _RideCard(ride: card.ride, when: card.when,
        // "18 joined" ("18 going" for a planned ride) as in the design; the green tick says when the rider is one of them.
        detail: [?(joinedCount(card.ride) ?? (card.ride.joined ? 'Joined' : card.ride.going ? 'Going' : null)), card.detail].join(' · '),
        onTap: () async {
          await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => RideScreen(community: card.community, rideId: card.ride.id)));
          if (mounted) _load();
        }),
      if (overview != null && cards.isEmpty)
        InlineState(icon: _filter == RidesFilter.past ? Icons.history : Icons.calendar_today_outlined, title: empty.$1, message: empty.$2,
          actionLabel: _filter == RidesFilter.past ? null : 'Groups', onAction: () => ShellScope.of(context).select(AppTab.groups)),
      if (cards.isNotEmpty && filter.isNotEmpty && visible.isEmpty) Text('No rides match “${_query.trim()}”.', style: AppText.muted),
      if (_moreError != null) InlineState(kind: StateKind.error, title: 'More rides could not be loaded', message: _moreError!.message),
      if ((_filter == RidesFilter.past ? overview?.historyCursor : overview?.ridesCursor) != null) OutlinedButton(
        onPressed: _loadingMore ? null : _loadMore,
        child: Text(_loadingMore ? 'Loading…' : _filter == RidesFilter.past ? 'Show more past rides' : 'Show more rides')),
    ]);
  }
}

class _RideCard extends StatelessWidget {
  const _RideCard({required this.ride, required this.when, required this.detail, required this.onTap});
  final Ride ride;
  final String when;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlineCard(onTap: onTap, semanticLabel: '${ride.title}, $when, ${ride.joined ? 'you joined, ' : ride.going ? "you're going, " : ''}$detail',
        padding: const EdgeInsets.all(Space.md), child: Row(children: [
      Artwork(seed: ride.id, ride: true, width: 96, height: 88),
      const SizedBox(width: Space.lg),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(child: Text(ride.title, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (ride.state == RideState.active) Container(
            margin: const EdgeInsets.only(left: Space.sm),
            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
            decoration: BoxDecoration(color: AppColors.successBackground, borderRadius: BorderRadius.circular(999)),
            child: const Text('Live', style: TextStyle(fontFamily: 'Montserrat', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.successText))),
        ]),
        const SizedBox(height: 2),
        Text(when, style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: Space.xs),
        Row(children: [
          Icon(ride.yours ? Icons.check_circle : Icons.person_outline, size: 16, color: ride.yours ? AppColors.successText : AppColors.iconMuted),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(detail, style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
      ])),
      const Icon(Icons.chevron_right, color: AppColors.iconMuted),
    ]));
  }
}
