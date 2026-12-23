import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../api/overview.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/leaders_plan_sheet.dart';
import '../widgets/ride_art.dart';
import '../widgets/road_sign.dart';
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

/// Home (design pages 10–15).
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
      builder: (_) => LightOnly(child: LiveRideScreen(community: item.community, rideId: item.ride.id, openSos: sos, openPtt: ptt))));
    if (mounted) _load();
  }

  Future<void> _createRide() async {
    final overview = _overview;
    if (overview == null) {
      _explain(_sessionEnded ? 'Sign in again to plan a ride.' : 'Your communities have not loaded yet. Pull down to try again.');
      return;
    }
    final leads = overview.communities.where((c) => c.role.canManage).toList();
    if (leads.isEmpty) {
      // Only Leaders and Co-leaders plan rides: say so, with the two ways forward (design page 14).
      await showLeadersPlanSheet(context, inCommunities: overview.communities.isNotEmpty);
      return;
    }
    final created = await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<CreatedRide>(
      builder: (_) => CreateRideScreen(communities: leads, initial: leads.first)));
    if (created == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => RideScreen(community: created.community, rideId: created.rideId)));
    if (mounted) _load();
  }

  bool get _sessionEnded => _error?.kind == ApiFailure.authentication;

  void _explain(String message) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final firstName = (auth.account?.displayName.trim().split(RegExp(r'\s+')).first ?? '').isEmpty
        ? 'Rider' : auth.account!.displayName.trim().split(RegExp(r'\s+')).first;
    final overview = _overview;
    final live = overview?.rides.where((r) => r.ride.state == RideState.active && r.ride.joined).firstOrNull;
    final next = live ?? (overview == null || overview.upcoming.isEmpty ? null : overview.upcoming.first);
    final shell = ShellScope.of(context);
    final ended = _sessionEnded && overview == null;
    const liveOnly = 'PTT and SOS turn on when you join a live ride. Find one in Rides.';

    return PageBody(onRefresh: _load, gap: Space.xl, children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(greeting(), style: context.type.greeting),
          Semantics(header: true, child: Text(firstName, style: AppText.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ])),
        RoundIcon(icon: Icons.notifications_none_rounded, label: 'Ride updates', onPressed: () => shell.select(AppTab.rides)),
      ]),

      if (ended) _SessionEndedCard(onSignIn: () => AuthScope.read(context).endSession())
      else if (_loading && overview == null) const InlineState(kind: StateKind.loading, title: 'Loading your rides…')
      else if (_error != null && overview == null) InlineState.forError(_error!, title: 'Rides unavailable', onRetry: _load)
      else if (overview != null && overview.communities.isEmpty) _FirstDayPoster(onGroups: () => shell.select(AppTab.groups))
      else if (next != null) Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: Text(next.ride.state == RideState.active ? 'Happening now' : 'Upcoming Ride', style: AppText.section)),
        const SizedBox(height: Space.md),
        _Poster(item: next, onTap: () => _openRide(next)),
      ])
      else if (overview != null) Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('Upcoming Ride', style: AppText.section)),
        const SizedBox(height: Space.md),
        InlineState(icon: Icons.calendar_today_outlined, title: 'No rides planned yet',
          message: 'Plan a ride and it will show up here.', actionLabel: 'Plan', onAction: _createRide),
      ]),
      // Rides from communities that failed to load are missing, not absent: say so rather than look complete.
      if (overview != null && overview.partial) InlineState(kind: StateKind.error, title: "Some of your communities couldn't load",
        message: 'Rides from them may be missing.', actionLabel: 'Retry', onAction: _loading ? null : _load),

      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: QuickAction(icon: Icons.add, label: 'Create Ride', locked: ended, onTap: _createRide,
            lockedHint: 'Locked. Sign in again to use it.')),
          const SizedBox(width: Space.sm),
          Expanded(child: QuickAction(icon: Icons.route_outlined, label: 'Join Ride', locked: ended,
            lockedHint: 'Locked. Sign in again to use it.',
            onTap: ended ? () => _explain('Sign in again to join a ride.') : () => shell.select(AppTab.rides, rides: RidesFilter.upcoming))),
          const SizedBox(width: Space.sm),
          Expanded(child: QuickAction(icon: Icons.mic_none_rounded, label: 'PTT', locked: live == null, tone: QuickTone.ptt,
            onTap: live == null ? () => _explain(ended ? 'Sign in again, then join a live ride to use PTT.' : liveOnly)
                : () => _openLive(live, ptt: true))),
          const SizedBox(width: Space.sm),
          Expanded(child: QuickAction(icon: Icons.warning_amber_rounded, label: 'SOS', locked: live == null, tone: QuickTone.sos,
            // Opening the live screen with SOS still goes through every guard and the confirmation sheet there.
            onTap: live == null ? () => _explain(ended ? 'Sign in again, then join a live ride to use SOS.' : liveOnly)
                : () => _openLive(live, sos: true))),
        ]),
        const SizedBox(height: Space.md),
        Text(ended ? 'In an emergency, call your local emergency number.'
            : live != null ? 'SOS alerts your ride, not emergency services. In an emergency, call your local emergency number.'
            : 'PTT and SOS turn on when you join a live ride. In an emergency, call your local emergency number.',
          style: context.type.muted.copyWith(fontSize: 12, color: context.colors.textMuted)),
      ]),

      if (!ended) Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (live != null) ...[
          Semantics(header: true, child: const Text('Your live map', style: AppText.section)),
          const SizedBox(height: Space.md),
        ],
        _MapCard(live: live?.ride, onTap: live == null ? () => shell.select(AppTab.rides) : () => _openLive(live)),
      ]),

      if (!ended) Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: const Text('Community Activity', style: AppText.section)),
        const SizedBox(height: Space.sm),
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
      for (final entry in entries.take(3)) Semantics(container: true, button: true, excludeSemantics: true,
        label: '${entry.item.community.name}, ${entry.text}, ${timeAgo(entry.at)}',
        child: InkWell(onTap: () => _openRide(entry.item), child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colors.border))),
          child: Row(children: [
            RideArt(seed: entry.item.ride.id, width: 48, height: 48, radius: Radii.md),
            const SizedBox(width: Space.md),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(entry.text, style: AppText.title.copyWith(fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(entry.item.community.name, style: context.type.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
            ])),
            const SizedBox(width: Space.sm),
            Text(timeAgo(entry.at), style: context.type.caption.copyWith(color: context.colors.textMuted)),
          ]),
        ))),
    ];
  }
}

/// Design page 10: a rider with no community yet is shown the way to Groups.
class _FirstDayPoster extends StatelessWidget {
  const _FirstDayPoster({required this.onGroups});
  final VoidCallback onGroups;

  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(Radii.poster), child: Stack(children: [
    const Positioned.fill(child: BrandArt('assets/art/roads/alpine.svg', alignment: Alignment.bottomCenter)),
    const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
      end: Alignment.bottomCenter, colors: [Colors.transparent, AppColors.shadowStrong, AppColors.nightGlass], stops: [0, 0.45, 1])))),
    Padding(padding: const EdgeInsets.fromLTRB(Space.lgPlus, 96, Space.lgPlus, Space.lgPlus), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text('Every ride starts with a crew.', style: AppText.section.copyWith(fontSize: 30, height: 1.05,
          color: Colors.white))),
        const SizedBox(height: Space.sm),
        Text('Join or start a community and its rides will show up here.', style: AppText.body.copyWith(fontSize: 14, color: Colors.white)),
        const SizedBox(height: Space.lg),
        FilledButton(onPressed: onGroups, style: FilledButton.styleFrom(minimumSize: const Size(96, 48)), child: const Text('Groups')),
      ])),
  ]));
}

/// Design page 15: the server refused the session, so Retry could never work. All quick actions lock until sign-in.
class _SessionEndedCard extends StatelessWidget {
  const _SessionEndedCard({required this.onSignIn});
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Container(
    padding: const EdgeInsets.all(Space.lgPlus),
    decoration: BoxDecoration(color: context.colors.noticeBackground, borderRadius: BorderRadius.circular(Radii.card)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(alignment: Alignment.centerLeft, child: Icon(Icons.lock_outline, color: context.colors.noticeText)),
      const SizedBox(height: Space.md),
      Semantics(header: true, child: const Text('Your session ended.', style: AppText.section)),
      const SizedBox(height: Space.sm),
      const Text('Sign in again to see your rides. Nothing you saved is lost.', style: AppText.body),
      const SizedBox(height: Space.lg),
      FilledButton(onPressed: onSignIn, child: const Text('Sign in again')),
    ]),
  ));
}

/// The design's "Nearby Riders" map. It is always an illustration: no rider pins, avatars or counts, live ride or not.
/// During the rider's live ride it names that ride and leads to the live map, where the rider chooses to see positions.
class _MapCard extends StatelessWidget {
  const _MapCard({required this.live, required this.onTap});
  final Ride? live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ride = live;
    return OutlineCard(padding: EdgeInsets.zero, onTap: onTap,
      semanticLabel: ride == null ? 'Nearby Riders, shown on live rides only' : 'Open the live map of ${ride.title}',
      child: ExcludeSemantics(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 96, child: BrandArt('assets/art/maps/home-map.svg')),
        Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.border))),
          child: Row(children: [
            Flexible(child: Text(ride?.title ?? 'Nearby Riders', maxLines: 1, overflow: TextOverflow.ellipsis,
              style: AppText.title.copyWith(fontSize: 14))),
            const SizedBox(width: Space.md),
            Expanded(child: Text(ride == null ? 'Shown on live rides only' : 'Open the live map', maxLines: 2,
              textAlign: TextAlign.end, style: context.type.muted.copyWith(fontSize: 12))),
            Icon(Icons.chevron_right, color: context.colors.iconMuted),
          ]),
        ),
      ])));
  }
}

/// Design pages 11 and 12: the next ride as a poster, with its plate (or the LIVE sign) and an arrow.
class _Poster extends StatelessWidget {
  const _Poster({required this.item, required this.onTap});
  final CommunityRide item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ride = item.ride;
    final joined = joinedText(ride);
    final active = ride.state == RideState.active;
    // As in the design: "You and 17 others joined" on a live ride, "7:00 AM · You and 17 others going" on a planned one.
    final line = active ? joined ?? item.community.name : '${clockTime(ride.instant)} · ${joined ?? item.community.name}';
    return Semantics(container: true, button: true, excludeSemantics: true,
      label: '${ride.title} in ${item.community.name}, ${active ? 'live now' : rideWhen(ride.instant)}${joined == null ? '' : ', $joined'}',
      child: Material(
        color: AppColors.nightCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.poster)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Stack(children: [
          Positioned.fill(child: RideArt(seed: ride.id, alignment: Alignment.bottomCenter)),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
            end: Alignment.bottomCenter, colors: [Colors.transparent, AppColors.shadow, AppColors.nightGlass], stops: [0.35, 0.6, 1])))),
          Padding(padding: const EdgeInsets.all(Space.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (active) const RideSign(state: RideState.active) else RidePlate(ride: ride, size: 48),
            const SizedBox(height: 72),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ride.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: AppText.section.copyWith(fontSize: 26, height: 1.05, color: Colors.white)),
                const SizedBox(height: 2),
                Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.type.caption.copyWith(color: Colors.white)),
              ])),
              const SizedBox(width: Space.md),
              Container(width: 44, height: 44, decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(Radii.field)),
                child: const Icon(Icons.arrow_forward, color: Colors.white)),
            ]),
          ])),
        ])),
      ));
  }
}
