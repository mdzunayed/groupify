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
import '../widgets/sheets.dart';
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

/// Home (design pages 10–16): a full-bleed poster of the next ride, and the rest of the page on a sheet over its foot.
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

  /// A tap on locked PTT or SOS (design page 14): says they work on live rides, with the emergency line and the way to
  /// one. Sends nothing.
  Future<void> _explainLocked(String what) async {
    final shell = ShellScope.of(context);
    final see = await showInfoSheet(context, icon: Icons.lock_outline, title: '$what works on live rides',
      message: what == 'SOS'
          ? 'It alerts the riders who joined the same live ride. You are not in one right now, so nobody would see it.'
          : 'The push-to-talk channel opens for the riders who joined the same live ride. You are not in one right now.',
      notice: const EmergencyNote('In an emergency, call your local emergency number.'),
      actionLabel: 'See upcoming rides');
    if (see && mounted) shell.select(AppTab.rides, rides: RidesFilter.upcoming);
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
    final loading = _loading && overview == null && !ended;

    final header = _Greeting(name: firstName, onBell: () => shell.select(AppTab.rides));
    final Widget poster;
    if (ended) {
      poster = Poster(asset: RideArt.poster('night'), top: header, bottom: _SessionEnded(onSignIn: () => AuthScope.read(context).endSession()));
    } else if (loading) {
      poster = _LoadingPoster(header: _Greeting(name: firstName, onBell: () => shell.select(AppTab.rides), onArt: false));
    } else if (overview == null) {
      // The load failed: the reason and Retry are in the sheet below.
      poster = _LoadingPoster(header: _Greeting(name: firstName, onBell: () => shell.select(AppTab.rides), onArt: false), bars: false);
    } else if (overview.communities.isEmpty) {
      poster = Poster(asset: RideArt.poster('alpine'), top: header, bottom: _FirstDay(onGroups: () => shell.select(AppTab.groups)));
    } else if (next != null) {
      poster = Poster(asset: RideArt.posterFor(next.ride.id), top: header,
        middle: Padding(padding: const EdgeInsets.only(top: Space.sm), child: next.ride.state == RideState.active
            ? const RideSign(state: RideState.active) : RidePlate(ride: next.ride, size: 56)),
        bottom: _NextRide(item: next, onTap: () => _openRide(next)));
    } else {
      poster = Poster(asset: RideArt.poster('sunrise'), top: header, bottom: _NoRides(onPlan: _createRide));
    }

    final content = <Widget>[
      if (loading) ...[
        Row(children: [for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: Space.sm),
          const Expanded(child: SkeletonBlock(height: 88)),
        ]]),
        const SkeletonBlock(height: 120),
        const Row(children: [SkeletonBlock(width: 52, height: 52, radius: Radii.field), SizedBox(width: Space.md),
          Expanded(child: SkeletonBlock(height: 16, radius: Radii.sign))]),
      ] else ...[
        if (!ended && _error != null && overview == null) InlineState.forError(_error!, title: 'Rides unavailable', onRetry: _load),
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
              onTap: live == null ? () => ended ? _explain('Sign in again, then join a live ride to use PTT.') : _explainLocked('PTT')
                  : () => _openLive(live, ptt: true))),
            const SizedBox(width: Space.sm),
            Expanded(child: QuickAction(icon: Icons.warning_amber_rounded, label: 'SOS', locked: live == null, tone: QuickTone.sos,
              // Opening the live screen with SOS still goes through every guard and the confirmation sheet there.
              onTap: live == null ? () => ended ? _explain('Sign in again, then join a live ride to use SOS.') : _explainLocked('SOS')
                  : () => _openLive(live, sos: true))),
          ]),
          const SizedBox(height: Space.md),
          Text(ended ? 'In an emergency, call your local emergency number.'
              : live != null ? 'SOS alerts your ride, not emergency services. In an emergency, call your local emergency number.'
              : 'PTT and SOS turn on when you join a live ride. In an emergency, call your local emergency number.',
            style: context.type.muted.copyWith(fontSize: 12)),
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
      ],
    ];

    return RefreshIndicator(onRefresh: _load, edgeOffset: MediaQuery.paddingOf(context).top, child: ListView(
      padding: EdgeInsets.zero, physics: const AlwaysScrollableScrollPhysics(), children: [
        poster,
        PosterSheet(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.lgPlus, Space.lgPlus, Space.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < content.length; i++) ...[if (i > 0) const SizedBox(height: Space.xl), content[i]],
          ]))))),
      ]));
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

/// "Good morning," and the rider's first name, with the bell: white on the poster, ink on the loading block.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.name, required this.onBell, this.onArt = true});
  final String name;
  final VoidCallback onBell;
  final bool onArt;

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(greeting(), style: context.type.greeting.copyWith(color: onArt ? Colors.white : null)),
      Semantics(header: true, child: Text(name, style: AppText.name.copyWith(color: onArt ? Colors.white : context.colors.text),
        maxLines: 1, overflow: TextOverflow.ellipsis)),
    ])),
    RoundIcon(icon: Icons.notifications_none_rounded, label: 'Ride updates', onPressed: onBell, translucent: onArt),
  ]);
}

/// Design page 12: while rides load, a plain block where the poster goes, with grey bars, so the page keeps its shape.
/// With [bars] off it is the plain block a failed load leaves above its notice.
class _LoadingPoster extends StatelessWidget {
  const _LoadingPoster({required this.header, this.bars = true});
  final Widget header;
  final bool bars;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(color: c.poster, child: Padding(
      padding: EdgeInsets.fromLTRB(Space.lgPlus, MediaQuery.paddingOf(context).top + Space.sm, Space.lgPlus, Space.lg + Radii.poster),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        header,
        SizedBox(height: bars ? 120 : 48),
        // The page keeps its shape and says what it is doing.
        if (bars) Semantics(container: true, liveRegion: true, label: 'Loading your rides…', child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            SkeletonBlock(width: 110, height: 14, radius: Radii.sign, color: c.surface),
            const SizedBox(height: Space.md),
            SkeletonBlock(width: 220, height: 36, radius: Radii.sign, color: c.surface),
            const SizedBox(height: Space.md),
            SkeletonBlock(width: 176, height: 14, radius: Radii.sign, color: c.surface),
          ])),
      ])));
  }
}

/// Design page 10: a rider with no community yet is shown the way to Groups.
class _FirstDay extends StatelessWidget {
  const _FirstDay({required this.onGroups});
  final VoidCallback onGroups;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Semantics(header: true, child: Text('Every ride starts with a crew.',
      style: AppText.display.copyWith(fontSize: 38, color: Colors.white))),
    const SizedBox(height: Space.sm),
    Text('Join or start a community and its rides will show up here.', style: AppText.body.copyWith(color: Colors.white)),
    const SizedBox(height: Space.lg),
    FilledButton(onPressed: onGroups, style: FilledButton.styleFrom(minimumSize: const Size(112, 52)), child: const Text('Groups')),
  ]);
}

/// Design page 16: the server refused the session, so Retry could never work. All quick actions lock until sign-in.
class _SessionEnded extends StatelessWidget {
  const _SessionEnded({required this.onSignIn});
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 6),
      decoration: BoxDecoration(color: context.colors.noticeBackground, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.lock_outline, size: 16, color: context.colors.noticeText),
        const SizedBox(width: 6),
        Text('Signed out', style: context.type.caption.copyWith(color: context.colors.noticeText, fontWeight: FontWeight.w700)),
      ])),
    const SizedBox(height: Space.md),
    Semantics(header: true, child: Text('Your session ended.', style: AppText.display.copyWith(fontSize: 38, color: Colors.white))),
    const SizedBox(height: Space.sm),
    Text('Sign in again to see your rides. Nothing you saved is lost.', style: AppText.body.copyWith(color: Colors.white)),
    const SizedBox(height: Space.lg),
    FilledButton(onPressed: onSignIn, style: FilledButton.styleFrom(minimumSize: const Size(160, 52)), child: const Text('Sign in again')),
  ]));
}

/// Communities loaded, but none has a ride planned.
class _NoRides extends StatelessWidget {
  const _NoRides({required this.onPlan});
  final VoidCallback onPlan;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('Upcoming Ride', style: context.type.caption.copyWith(color: Colors.white)),
    const SizedBox(height: 2),
    Semantics(header: true, child: Text('No rides planned yet', style: AppText.name.copyWith(color: Colors.white))),
    const SizedBox(height: Space.xs),
    Text('Plan a ride and it will show up here.', style: AppText.body.copyWith(color: Colors.white)),
    const SizedBox(height: Space.lg),
    TextButton(onPressed: onPlan, style: TextButton.styleFrom(backgroundColor: AppColors.brand, foregroundColor: Colors.white,
      minimumSize: const Size(112, 52), padding: const EdgeInsets.symmetric(horizontal: Space.xl), textStyle: AppText.button,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button))), child: const Text('Plan')),
  ]);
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
        SizedBox(height: 96, child: BrandArt(Theme.of(context).brightness == Brightness.dark
            ? 'assets/art/maps/home-map-dark.svg' : 'assets/art/maps/home-map.svg')),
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

/// Design pages 11 and 13: the next ride on the poster, "Upcoming Ride" or "Happening now", with an arrow into it.
class _NextRide extends StatelessWidget {
  const _NextRide({required this.item, required this.onTap});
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
      label: '${active ? 'Happening now' : 'Upcoming Ride'}: ${ride.title} in ${item.community.name}, '
          '${active ? 'live now' : rideWhen(ride.instant)}${joined == null ? '' : ', $joined'}',
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(Radii.card), child: Row(
        crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(active ? 'Happening now' : 'Upcoming Ride', style: context.type.caption.copyWith(color: Colors.white)),
            const SizedBox(height: 2),
            Text(ride.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.name.copyWith(color: Colors.white)),
            const SizedBox(height: 2),
            Text(line, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: context.type.caption.copyWith(color: Colors.white, fontSize: 13)),
          ])),
          const SizedBox(width: Space.md),
          Container(width: 48, height: 48, decoration: BoxDecoration(color: AppColors.brand, borderRadius: BorderRadius.circular(Radii.field)),
            child: const Icon(Icons.arrow_forward, color: Colors.white)),
        ])));
  }
}
