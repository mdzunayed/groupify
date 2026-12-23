import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/overview.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ride_art.dart';
import '../widgets/road_sign.dart';
import 'ride_screen.dart';
import 'shell.dart';

enum RidesFilter { upcoming, mine, past }

/// Rides (design page 20): Upcoming / My Rides / Past across the rider's communities.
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
  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _overview == null && _error == null) _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final overview = await loadOverview(AuthScope.read(context).api, history: true);
      if (mounted) setState(() { _overview = overview; _loading = false; });
    } on ApiException catch (error) {
      if (mounted) setState(() { _error = error; _loading = false; });
    }
  }

  /// The plate shows the day, so the card says the time: "Riding since 8:00 AM", "7:00 AM", or when it starts.
  static String _when(Ride ride) => switch (ride.state) {
    RideState.active => ride.startedAt == null ? 'Live now' : 'Riding since ${clockTime(ride.startedAt!)}',
    _ => ride.scheduledFor == null ? 'Starts when the group is ready' : clockTime(ride.scheduledFor!),
  };

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final cards = <({Ride ride, Community community, String when, String detail})>[
      if (overview != null && _filter == RidesFilter.upcoming)
        for (final r in overview.upcoming) (ride: r.ride, community: r.community, when: _when(r.ride), detail: r.community.name),
      if (overview != null && _filter == RidesFilter.mine)
        for (final r in overview.upcoming.where((r) => r.ride.yours))
          (ride: r.ride, community: r.community, when: _when(r.ride), detail: r.community.name),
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
      if (_error != null && overview == null) InlineState.forError(_error!, title: 'Rides could not be loaded', onRetry: _load),
      if (overview?.partial ?? false)
        InlineState(kind: StateKind.error, title: 'Some communities did not load', message: 'Rides from those communities are missing.',
          actionLabel: 'Retry', onAction: _load),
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
      if (cards.isNotEmpty && filter.isNotEmpty && visible.isEmpty) Text('No rides match “${_query.trim()}”.', style: context.type.muted),
      if (overview?.moreCommunities ?? false)
        Text('Showing rides from your first 10 communities. Open a community in Groups to see the rest.', style: context.type.muted),
    ]);
  }
}

/// A ride card (design page 20): the date plate (or NOW LIVE), the name, its time, who is going and its road scene.
class _RideCard extends StatelessWidget {
  const _RideCard({required this.ride, required this.when, required this.detail, required this.onTap});
  final Ride ride;
  final String when;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlineCard(onTap: onTap, semanticLabel: '${ride.title}, ${plateLabel(ride)}, $when, '
        '${ride.joined ? 'you joined, ' : ride.going ? "you're going, " : ''}$detail',
        padding: const EdgeInsets.all(Space.sm + 2), child: Row(children: [
      RidePlate(ride: ride, size: 52),
      const SizedBox(width: Space.md),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ride.title, style: AppText.section.copyWith(fontSize: 21, height: 1.1), maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text(when, style: AppText.label.copyWith(fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Row(children: [
          if (ride.yours) Padding(padding: EdgeInsets.only(right: Space.xs), child: Icon(Icons.check, size: 16, color: context.colors.successText)),
          Expanded(child: Text(detail, style: context.type.muted.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      ])),
      const SizedBox(width: Space.sm),
      RideArt(seed: ride.id, width: 64, height: 72, radius: Radii.field),
    ]));
  }
}
