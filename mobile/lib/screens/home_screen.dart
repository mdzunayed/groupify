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

/// "Upcoming Ride" and "Community Activity" headings, a step below the greeting as in design 04.
final _section = AppText.section.copyWith(fontSize: 20);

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

  /// The rider's profile name (Settings), read on its own so a failed ride query never changes the greeting.
  String? _profileName;

  /// Why the profile could not be read. The greeting then uses the signed-in account's own name, and says so.
  ApiException? _profileError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _overview == null && _error == null) _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final api = AuthScope.read(context).api;
    await Future.wait([_loadProfile(api), _loadOverview(api)]);
  }

  Future<void> _loadProfile(ApiClient api) async {
    try {
      final profile = await api.profile();
      if (mounted) setState(() { _profileName = profile?.displayName; _profileError = null; });
    } on ApiException catch (error) {
      // The greeting keeps the signed-in account's name and shows that the profile is not synced, with a retry.
      // A 401 is not shown: the session check signs the rider out instead.
      if (mounted) setState(() => _profileError = error.kind == ApiFailure.authentication ? null : error);
    }
  }

  Future<void> _loadOverview(ApiClient api) async {
    try {
      final overview = await loadOverview(api);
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

  /// PTT and SOS belong to a live ride the rider has joined. Without one they say so and offer the way there: a live ride
  /// in the rider's communities to join, else the upcoming rides.
  void _needsLiveRide({required bool sos}) {
    final shell = ShellScope.of(context);
    final joinable = _overview?.rides.where((r) => r.ride.state == RideState.active && !r.ride.joined).firstOrNull;
    final feature = sos ? 'SOS' : 'Push-to-talk';
    final where = joinable == null ? '$feature works during a live ride you have joined.'
        : '$feature works once you join a live ride. ${joinable.ride.title} is live now.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        duration: const Duration(seconds: 6),
        content: Text(sos ? '$where In an emergency, call your local emergency number.' : where),
        action: joinable == null
            ? SnackBarAction(label: 'Rides', onPressed: () => shell.select(AppTab.rides, rides: RidesFilter.upcoming))
            : SnackBarAction(label: 'Open ride', onPressed: () => _openRide(joinable)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    // The profile name the rider chose in Settings, else the name given when the account was created.
    final firstName = [_profileName, auth.account?.displayName]
        .map((name) => name?.trim().split(RegExp(r'\s+')).first ?? '')
        .firstWhere((name) => name.isNotEmpty, orElse: () => 'Rider');
    final overview = _overview;
    final next = overview == null || overview.upcoming.isEmpty ? null : overview.upcoming.first;
    final live = overview?.rides.where((r) => r.ride.state == RideState.active && r.ride.joined).firstOrNull;
    final shell = ShellScope.of(context);

    return PageBody(onRefresh: _load, top: Space.sm, gap: 20, children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(greeting(), style: AppText.greeting),
          Semantics(header: true, child: Text('$firstName 👋', style: AppText.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (_profileError != null) _ProfileNotSynced(onRetry: () => _loadProfile(AuthScope.read(context).api)),
        ])),
        HeaderIcon(icon: Icons.notifications_none_rounded, label: 'Ride updates', onPressed: () => shell.select(AppTab.rides)),
      ]),

      Row(children: [
        _QuickAction(icon: Icons.pedal_bike, label: 'Create Ride', onTap: _createRide),
        const SizedBox(width: 10),
        _QuickAction(icon: Icons.route_outlined, label: 'Join Ride', onTap: () => shell.select(AppTab.rides, rides: RidesFilter.upcoming)),
        const SizedBox(width: 10),
        _QuickAction(icon: Icons.sensors, label: 'PTT', live: live != null,
          onTap: live == null ? () => _needsLiveRide(sos: false) : () => _openLive(live, ptt: true)),
        const SizedBox(width: 10),
        _QuickAction(icon: Icons.warning_amber_rounded, label: 'SOS', danger: true, live: live != null,
          onTap: live == null ? () => _needsLiveRide(sos: true) : () => _openLive(live, sos: true)),
      ]),

      _MapCard(live: live != null, onTap: live == null ? () => shell.select(AppTab.rides) : () => _openLive(live)),

      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: Text('Upcoming Ride', style: _section)),
        const SizedBox(height: Space.md),
        if (_loading && overview == null) const InlineState(kind: StateKind.loading, title: 'Loading your rides…')
        else if (_error != null && overview == null) InlineState(kind: StateKind.error, title: 'Rides unavailable', message: _error!.message,
            actionLabel: 'Retry', onAction: _load)
        else if (next != null) _UpcomingCard(item: next, onTap: () => _openRide(next))
        else if (overview != null) InlineState(icon: Icons.calendar_today_outlined,
            title: overview.communities.isEmpty ? 'No communities yet' : 'No rides planned yet',
            message: overview.communities.isEmpty ? 'Create or join one to ride together.' : 'Plan one to see it here.',
            actionLabel: overview.communities.isEmpty ? 'Groups' : 'Plan',
            onAction: overview.communities.isEmpty ? () => shell.select(AppTab.groups) : _createRide),
      ]),

      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: Text('Community Activity', style: _section)),
        const SizedBox(height: Space.md),
        ..._activity(overview),
      ]),
    ]);
  }

  /// Activity built from the rides themselves: planned, started and finished. The two newest entries are shown, so the
  /// whole dashboard fits on one phone screen as in the design.
  List<Widget> _activity(RiderOverview? overview) {
    if (overview == null) {
      if (_loading) return [const InlineState(kind: StateKind.loading, title: 'Loading activity…')];
      // Activity is built from the communities' rides, so it cannot show when they could not be read.
      return [InlineState(kind: StateKind.error, title: 'Activity unavailable', message: _error?.message, actionLabel: 'Retry', onAction: _load)];
    }
    String named(String event, Ride ride) => ride.name == null ? event : '$event: ${ride.name}';
    final entries = <({CommunityRide item, String text, DateTime at})>[
      for (final item in overview.rides) ...[
        (item: item, text: named('New ride planned', item.ride), at: item.ride.createdAt),
        if (item.ride.startedAt != null) (item: item, text: named('Ride started', item.ride), at: item.ride.startedAt!),
        if (item.ride.endedAt != null) (item: item, text: named('Ride completed', item.ride), at: item.ride.endedAt!),
      ],
    ]..sort((a, b) => b.at.compareTo(a.at));
    if (entries.isEmpty) {
      return [const InlineState(icon: Icons.groups_outlined, title: 'No recent activity', message: 'New community rides show up here.')];
    }
    return [
      for (final (index, entry) in entries.take(2).indexed) Padding(padding: EdgeInsets.only(top: index == 0 ? 0 : Space.sm),
        child: _ActivityCard(community: entry.item.community, text: entry.text, at: entry.at, onTap: () => _openRide(entry.item))),
    ];
  }
}

/// One line under the greeting when the profile could not be read, so the name shown is never mistaken for a synced one.
class _ProfileNotSynced extends StatelessWidget {
  const _ProfileNotSynced({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(liveRegion: true, child: Row(children: [
      const Icon(Icons.sync_problem_rounded, size: 16, color: AppColors.iconMuted),
      const SizedBox(width: Space.xs),
      const Flexible(child: Text('Profile not synced', style: AppText.caption)),
      TextButton(onPressed: onRetry, style: TextButton.styleFrom(minimumSize: const Size(48, 32),
        padding: const EdgeInsets.symmetric(horizontal: Space.sm), visualDensity: VisualDensity.compact),
        child: const Text('Retry')),
    ]));
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap, this.danger = false, this.live = true});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  /// False for PTT and SOS outside a live ride: the card looks the same, and a tap explains what it needs.
  final bool live;

  @override
  Widget build(BuildContext context) {
    return Expanded(child: Semantics(button: true, label: label, hint: live ? null : 'Needs a live ride you have joined', excludeSemantics: true,
      child: Material(
        color: danger ? AppColors.dangerBackground : AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl),
          side: BorderSide(color: danger ? AppColors.dangerBorder : AppColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: AspectRatio(aspectRatio: 1.08, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 28, color: danger ? AppColors.danger : AppColors.text),
          const SizedBox(height: Space.sm),
          // One size for all four labels; only a large text setting shrinks one to fit its card.
          FittedBox(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Text(label, maxLines: 1,
            style: TextStyle(fontFamily: 'Montserrat', fontSize: 12, letterSpacing: -0.2, fontWeight: danger ? FontWeight.w700 : FontWeight.w600,
              color: danger ? AppColors.dangerText : AppColors.text)))),
        ]))),
      )));
  }
}

/// The design's "Nearby Riders" map. Other riders' positions load only on the live ride screen, after the rider chooses
/// to show them (ADR-033), so Home draws the map without their markers: during a live ride the rider joined it marks the
/// rider's own place and opens that screen.
class _MapCard extends StatelessWidget {
  const _MapCard({required this.live, required this.onTap});
  final bool live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(button: true, label: live ? 'Nearby Riders. Open your live ride to see riders' : 'Nearby Riders. Riders appear during a live ride',
      excludeSemantics: true,
      child: OutlineCard(padding: EdgeInsets.zero, onTap: onTap, child: AspectRatio(aspectRatio: 2.35, child: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/images/map-preview.png', fit: BoxFit.cover),
        Positioned(top: Space.md, left: Space.md, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(999),
            boxShadow: [BoxShadow(color: AppColors.ink.withValues(alpha: 0.10), blurRadius: 10, offset: const Offset(0, 2))]),
          child: const Text('Nearby Riders', style: TextStyle(fontFamily: 'Montserrat', fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text)),
        )),
        if (live) const Align(alignment: Alignment(0.32, 0.24), child: _Puck()),
        Positioned(left: Space.md, bottom: Space.md, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.sm + 2, vertical: Space.xs),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(live ? Icons.touch_app_outlined : Icons.info_outline, size: 14, color: AppColors.textMuted),
            const SizedBox(width: Space.xs),
            Text(live ? 'Tap to see riders on your ride' : 'Riders appear during a live ride', style: AppText.caption),
          ]),
        )),
      ]))));
  }
}

/// The rider's own heading puck: a blue disc with a white rim inside a soft halo.
class _Puck extends StatelessWidget {
  const _Puck();

  @override
  Widget build(BuildContext context) {
    return Container(width: 40, height: 40, alignment: Alignment.center,
      decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.18), shape: BoxShape.circle,
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.28), width: 2)),
      child: Container(width: 28, height: 28, decoration: BoxDecoration(color: AppColors.brand, shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5)), child: const Icon(Icons.navigation, size: 15, color: Colors.white)));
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
      Artwork(seed: ride.id, ride: true, width: 64, height: 64, radius: Radii.md),
      const SizedBox(width: Space.md),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ride.title, style: AppText.title.copyWith(fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text(rideWhen(ride.instant), style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
        // As in the design, "18 joined" ("18 going" for a planned ride); with nobody going yet, it names its community.
        Text(joined ?? item.community.name, style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
      ])),
      const SizedBox(width: Space.sm),
      Container(width: 44, height: 36, decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(Radii.md)),
        child: const Icon(Icons.arrow_forward, size: 20, color: Colors.white)),
    ]));
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.community, required this.text, required this.at, required this.onTap});
  final Community community;
  final String text;
  final DateTime at;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlineCard(semanticLabel: '${community.name}, $text, ${timeAgo(at)}', onTap: onTap, child: Row(children: [
      Artwork(seed: community.id, width: 48, height: 48, radius: Radii.md),
      const SizedBox(width: Space.md),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(community.name, style: AppText.title.copyWith(fontSize: 16), maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: Space.sm),
          Text(timeAgo(at), style: AppText.caption.copyWith(fontWeight: FontWeight.w400)),
        ]),
        Text(text, style: AppText.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
      ])),
    ]));
  }
}
