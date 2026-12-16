import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/overview.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'create_ride_screen.dart';
import 'live_ride_screen.dart';
import 'ride_screen.dart';
import 'rides_screen.dart';
import 'shell.dart';

enum RideActivity { planned, started, completed }

/// One line of Community Activity, naming the ride as in design 04 ("New ride planned: Hilltop Sunrise").
/// Rides created without a title are described without inventing one.
String activityText(Ride ride, RideActivity activity) {
  final name = ride.name?.trim();
  final named = name != null && name.isNotEmpty;
  return switch (activity) {
    RideActivity.planned => named ? 'New ride planned: $name' : 'New ride planned',
    RideActivity.started => named ? 'Ride started: $name' : 'A ride started',
    RideActivity.completed => named ? 'Ride completed: $name' : 'A ride was completed',
  };
}

/// 04 · Home Dashboard.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  RiderOverview? _overview;
  ApiException? _error;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _overview == null && _error == null) _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final overview = await loadOverview(AuthScope.read(context).api);
      if (mounted) setState(() { _overview = overview; _loading = false; });
    } on ApiException catch (error) {
      if (mounted) setState(() { _error = error; _loading = false; });
    }
  }

  Future<void> _openRide(CommunityRide item) async {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => RideScreen(community: item.community, rideId: item.ride.id)));
    if (mounted) _load();
  }

  Future<void> _openLive(CommunityRide item, {bool sos = false, bool ptt = false}) async {
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<LiveRideExit>(
      builder: (_) => LiveRideScreen(community: item.community, rideId: item.ride.id, openSos: sos, openPtt: ptt)));
    if (mounted) _load();
  }

  Future<void> _createRide() async {
    final leads = _overview?.communities.where((c) => c.role.canManage).toList() ?? [];
    if (leads.isEmpty) {
      // Only Leaders and Co-leaders plan rides; Groups is where a rider creates or finds a community.
      ShellScope.of(context).select(AppTab.groups);
      return;
    }
    final created = await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<CreatedRide>(
      builder: (_) => CreateRideScreen(communities: leads, initial: leads.first)));
    if (created == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => RideScreen(community: created.community, rideId: created.rideId)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final firstName = (auth.account?.displayName.trim().split(RegExp(r'\s+')).first ?? '').isEmpty
        ? 'Rider' : auth.account!.displayName.trim().split(RegExp(r'\s+')).first;
    final overview = _overview;
    final next = overview == null || overview.upcoming.isEmpty ? null : overview.upcoming.first;
    final live = overview?.rides.where((r) => r.ride.state == RideState.active && r.ride.joined).firstOrNull;
    final shell = ShellScope.of(context);

    return PageBody(onRefresh: _load, gap: Space.xl, children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(greeting(), style: AppText.greeting),
          Semantics(header: true, child: Text('$firstName 👋', style: AppText.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ])),
        HeaderIcon(icon: Icons.notifications_none_rounded, label: 'Ride updates', onPressed: () => shell.select(AppTab.rides)),
      ]),

      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _QuickAction(icon: Icons.pedal_bike, label: 'Create Ride', onTap: _createRide),
          const SizedBox(width: Space.md),
          _QuickAction(icon: Icons.route_outlined, label: 'Join Ride', onTap: () => shell.select(AppTab.rides, rides: RidesFilter.upcoming)),
          const SizedBox(width: Space.md),
          _QuickAction(icon: Icons.sensors, label: 'PTT', onTap: live == null ? null : () => _openLive(live, ptt: true)),
          const SizedBox(width: Space.md),
          _QuickAction(icon: Icons.warning_amber_rounded, label: 'SOS', danger: true,
            onTap: live == null ? null : () => _openLive(live, sos: true)),
        ]),
        if (live == null && !(_loading && overview == null)) Padding(padding: const EdgeInsets.only(top: Space.sm),
          child: Text('PTT and SOS turn on when you join a live ride.', style: AppText.caption.copyWith(fontWeight: FontWeight.w400))),
      ]),

      _MapCard(live: live?.ride, onTap: live == null ? () => shell.select(AppTab.rides) : () => _openLive(live)),

      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('Upcoming Ride', style: AppText.section)),
        const SizedBox(height: Space.md),
        if (_loading && overview == null) const InlineState(kind: StateKind.loading, title: 'Loading your rides…')
        else if (_error != null && overview == null) InlineState(kind: StateKind.error, title: 'Rides unavailable', message: _error!.message,
            actionLabel: 'Retry', onAction: _load)
        else if (next != null) _UpcomingCard(item: next, onTap: () => _openRide(next))
        else if (overview != null) InlineState(icon: Icons.calendar_today_outlined,
            title: overview.communities.isEmpty ? 'No communities yet' : 'No rides planned yet',
            message: overview.communities.isEmpty ? 'Create or join a community to ride together.' : 'Plan a ride and it will show up here.',
            actionLabel: overview.communities.isEmpty ? 'Groups' : 'Plan',
            onAction: overview.communities.isEmpty ? () => shell.select(AppTab.groups) : _createRide),
        // Rides from communities that failed to load are missing, not absent: say so rather than look complete.
        if (overview != null && overview.partial) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Row(children: [
          Expanded(child: Text("Some of your communities couldn't load, so rides may be missing.",
            style: AppText.caption.copyWith(fontWeight: FontWeight.w400))),
          TextButton(onPressed: _loading ? null : _load, child: const Text('Retry')),
        ])),
      ]),

      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('Community Activity', style: AppText.section)),
        const SizedBox(height: Space.md),
        ..._activity(overview),
      ]),
    ]);
  }

  /// Activity built from the rides themselves: planned, started and finished.
  List<Widget> _activity(RiderOverview? overview) {
    if (overview == null) {
      return [if (!_loading) const InlineState(icon: Icons.groups_outlined, title: 'Activity unavailable',
        message: 'Community activity appears once your rides load.')];
    }
    final entries = <({CommunityRide item, String text, DateTime at})>[
      // Each ride appears once, at its latest step, so one busy ride does not crowd out the rest.
      for (final item in overview.rides)
        if (item.ride.endedAt != null) (item: item, text: activityText(item.ride, RideActivity.completed), at: item.ride.endedAt!)
        else if (item.ride.startedAt != null) (item: item, text: activityText(item.ride, RideActivity.started), at: item.ride.startedAt!)
        else (item: item, text: activityText(item.ride, RideActivity.planned), at: item.ride.createdAt),
    ]..sort((a, b) => b.at.compareTo(a.at));
    if (entries.isEmpty) {
      return [const InlineState(icon: Icons.groups_outlined, title: 'No recent activity', message: 'New rides in your communities will show up here.')];
    }
    return [
      for (final entry in entries.take(3)) Padding(padding: const EdgeInsets.only(bottom: Space.md), child: OutlineCard(
        semanticLabel: '${entry.item.community.name}, ${entry.text}, ${timeAgo(entry.at)}',
        onTap: () => _openRide(entry.item),
        child: Row(children: [
          Artwork(seed: entry.item.community.id, width: 64, height: 64),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(entry.item.community.name, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text(timeAgo(entry.at), style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
            ]),
            const SizedBox(height: 2),
            Text(entry.text, style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
        ]),
      )),
    ];
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Expanded(child: Semantics(button: true, enabled: enabled, label: label,
      hint: enabled ? null : 'Available during an active ride', excludeSemantics: true,
      child: Opacity(opacity: enabled ? 1 : 0.45, child: Material(
        color: danger ? AppColors.dangerBackground : AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl),
          side: BorderSide(color: danger ? AppColors.dangerBorder : AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: AspectRatio(aspectRatio: 1.08, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 28, color: danger ? AppColors.danger : AppColors.text),
          const SizedBox(height: Space.sm),
          FittedBox(child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.xs), child: Text(label,
            style: TextStyle(fontFamily: 'Montserrat', fontSize: 13, fontWeight: danger ? FontWeight.w700 : FontWeight.w600,
              color: danger ? AppColors.dangerText : AppColors.text)))),
        ]))),
      ))));
  }
}

/// The design's "Nearby Riders" map. Rider positions are only shared during an active ride,
/// so outside one this is an illustration with no markers. During the rider's live ride it names that ride and
/// leads to the live map; positions themselves stay on the live screen, where the rider chooses to see them.
class _MapCard extends StatelessWidget {
  const _MapCard({required this.live, required this.onTap});
  final Ride? live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ride = live;
    final caption = ride == null ? 'Riders show here during an active ride' : 'Tap to see riders on the live map';
    return Semantics(button: true, label: ride == null ? 'Start or join a ride' : 'Open the live map of ${ride.title}',
      excludeSemantics: true,
      child: OutlineCard(padding: EdgeInsets.zero, onTap: onTap, child: SizedBox(height: 176, child: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/images/map-preview.png', fit: BoxFit.cover),
        Positioned(top: Space.md, left: Space.md, right: Space.md, child: Align(alignment: Alignment.centerLeft, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(999),
            boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.08), blurRadius: 8, offset: const Offset(0, 2))]),
          child: Text(ride == null ? 'Nearby Riders' : 'Live · ${ride.title}', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Montserrat', fontSize: 14, fontWeight: FontWeight.w600)),
        ))),
        if (ride != null) Align(alignment: const Alignment(0.2, 0.1), child: Container(width: 52, height: 52, alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.2), shape: BoxShape.circle),
          child: Container(width: 36, height: 36, decoration: BoxDecoration(color: AppColors.brand, shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3)), child: const Icon(Icons.navigation, size: 18, color: Colors.white)))),
        Positioned(left: Space.md, right: Space.md, bottom: Space.md, child: Center(child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(999)),
          child: Text(caption, style: AppText.caption, maxLines: 1, overflow: TextOverflow.ellipsis)))),
      ]))));
  }
}

class _UpcomingCard extends StatelessWidget {
  const _UpcomingCard({required this.item, required this.onTap});
  final CommunityRide item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ride = item.ride;
    final joined = joinedText(ride);
    return OutlineCard(onTap: onTap, semanticLabel: '${ride.title} in ${item.community.name}, ${rideWhen(ride.instant)}'
        '${joined == null ? '' : ', $joined'}', child: Row(children: [
      Artwork(seed: ride.id, ride: true, width: 76, height: 76),
      const SizedBox(width: Space.lg),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ride.title, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text(rideWhen(ride.instant), style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
        // As in the design, "18 joined" ("18 going" for a planned ride); with nobody going yet, it names its community.
        Text(joined ?? item.community.name, style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
      ])),
      const SizedBox(width: Space.sm),
      Container(width: 52, height: 44, decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(Radii.md)),
        child: const Icon(Icons.arrow_forward, color: Colors.white)),
    ]));
  }
}
