import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../live/route_cache.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/formation.dart';
import '../widgets/member_avatar.dart';
import '../widgets/motion.dart';
import '../widgets/offline_notice.dart';
import '../widgets/ride_art.dart';
import '../widgets/road_sign.dart';
import '../widgets/route_line.dart';
import '../widgets/route_preview.dart';
import '../widgets/saved_routes.dart';
import '../widgets/sheets.dart';
import 'live_ride_screen.dart';
import 'route_edit_screen.dart';

enum _RideTab { overview, participants, route }

/// Ride details (design pages 23–27), with the action that fits the rider's role and the ride's state.
class RideScreen extends StatefulWidget {
  const RideScreen({super.key, required this.community, required this.rideId, this.routeCache});
  final Community community;
  final String rideId;

  /// Where the ride and its route are kept for offline use; the platform's store by default.
  final RouteCache? routeCache;

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  _RideTab _tab = _RideTab.overview;
  Ride? _ride;
  CommunityRole? _role;
  RoutePlan? _route;
  ApiException? _error;
  ApiException? _routeError;
  List<EmergencyRecord>? _emergencies;
  bool _emergenciesUnavailable = false;
  RideRiders? _riders;
  ApiException? _ridersError;
  bool _busy = false;
  bool _started = false;

  /// When the copy on this phone that is shown was saved; null when the ride came from the server (ADR-081).
  DateTime? _offlineSince;
  late final RouteCache _cache = widget.routeCache ?? RouteCache.platform();

  /// Actions wait while one runs, and while only the offline copy is shown.
  bool get _locked => _busy || _offlineSince != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    final account = AuthScope.read(context).account?.accountId;
    setState(() { _error = null; _routeError = null; });
    Map<String, dynamic> rideJson;
    try {
      rideJson = await api.rideJson(widget.community.id, widget.rideId);
      final result = ApiClient.parseRide(rideJson);
      if (!mounted) return;
      setState(() { _ride = result.ride; _role = result.role; _offlineSince = null; });
    } on ApiException catch (error) {
      // No answer at all: show the copy this phone kept, if there is one.
      final copy = error.kind == ApiFailure.network && account != null
          ? await _cache.read(account, widget.community.id, widget.rideId) : null;
      if (!mounted) return;
      if (copy != null) {
        // Who is riding is not kept on the phone; that section says it could not be loaded.
        setState(() { _ride = copy.ride; _role = copy.role; _route = copy.route; _offlineSince = copy.savedAt; _ridersError = error; });
      } else {
        setState(() => _error = error);
      }
      return;
    }
    await _loadRiders();
    try {
      final routeJson = await api.routeJson(widget.community.id, widget.rideId);
      if (mounted) setState(() => _route = RoutePlan.fromJson(routeJson));
      if (account != null) unawaited(_cache.keep(account, widget.community.id, widget.rideId, ride: rideJson, route: routeJson));
    } on ApiException catch (error) {
      if (mounted) setState(() => _routeError = error);
    }
    if (_ride?.state == RideState.completed) {
      try {
        final page = await api.emergencyHistory(widget.community.id, widget.rideId);
        if (mounted) setState(() { _emergencies = page.items; _emergenciesUnavailable = false; });
      } on ApiException {
        // Only riders who joined a completed ride may read its SOS record.
        if (mounted) setState(() => _emergenciesUnavailable = true);
      }
    }
  }

  Future<void> _loadRiders() async {
    final api = AuthScope.read(context).api;
    setState(() => _ridersError = null);
    try {
      if (api.appAccountId == null) await api.bootstrap();
      final riders = await api.participants(widget.community.id, widget.rideId);
      if (mounted) setState(() => _riders = riders);
    } on ApiException catch (error) {
      if (mounted) setState(() => _ridersError = error);
    }
  }

  bool get _canEditRoute => _ride?.state == RideState.draft && (_role ?? widget.community.role).canManage && _route != null;

  Future<void> _editRoute() async {
    final saved = await Navigator.of(context).push(MaterialPageRoute<RoutePlan>(
      builder: (_) => RouteEditScreen(community: widget.community, rideId: widget.rideId, plan: _route!, vehicle: _ride?.vehicleType)));
    if (!mounted) return;
    if (saved != null) {
      setState(() => _route = saved);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Route saved.')));
    }
    await _load();
  }

  Future<void> _openLive() async {
    final exit = await Navigator.of(context).push(MaterialPageRoute<LiveRideExit>(
      builder: (_) => LightOnly(child: LiveRideScreen(community: widget.community, rideId: widget.rideId))));
    if (!mounted) return;
    if (exit != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(exit == LiveRideExit.left ? 'You left the ride.' : 'The ride has ended.')));
    }
    await _load();
  }

  Future<void> _command(String action) async {
    if (action == 'leave') {
      final confirmed = await showConfirmSheet(context, title: 'Leave this ride?', message: 'You can join again while it is live.',
        confirmLabel: 'Leave ride', cancelLabel: 'Stay');
      if (!confirmed || !mounted) return;
    }
    if (action == 'start') {
      final ride = _ride!;
      final confirmed = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, useSafeArea: true,
        sheetAnimationStyle: Motion.sheetFor(context), builder: (_) => StartRideSheet(ride: ride, route: _route));
      if (confirmed != true || !mounted) return;
    }
    if (action == 'end') {
      final confirmed = await showConfirmSheet(context, title: 'End this ride?',
        message: 'Ending the ride closes participation and adds it to ride history.', confirmLabel: 'End ride', cancelLabel: 'Keep riding');
      if (!confirmed || !mounted) return;
    }
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    var done = false;
    try {
      await api.rideCommand(widget.community.id, widget.rideId, action);
      done = true;
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('${error.message} The ride was refreshed to show its current state.')));
    }
    if (!mounted) return;
    await _load();
    if (mounted) setState(() => _busy = false);
    // Joining a live ride goes straight to the live screen.
    if (mounted && done && action == 'join' && _ride?.state == RideState.active && _ride!.joined) await _openLive();
  }

  /// Says whether this rider is going to the planned ride (ADR-076), then shows the ride's new count and list.
  Future<void> _setGoing(bool going) async {
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await api.setGoing(widget.community.id, widget.rideId, going);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(going ? "You're going. The leader can see you're coming." : "You're no longer going.")));
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('${error.message} The ride was refreshed to show its current state.')));
    }
    if (!mounted) return;
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final role = _role ?? widget.community.role;
    return Scaffold(
      body: RefreshIndicator(onRefresh: _load, edgeOffset: MediaQuery.paddingOf(context).top, child: ListView(
        padding: EdgeInsets.zero, children: [
        // Design pages 31 and 65: the ride's poster runs behind the status bar, and the page rides up over its foot.
        Poster(asset: RideArt.posterFor(widget.rideId), minHeight: 300, topScrim: false,
          top: Row(children: [
            RoundIcon(icon: Icons.arrow_back, label: 'Back', onPressed: () => Navigator.of(context).pop(), translucent: true),
            const Spacer(),
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert, color: Colors.white),
              // The same dark glass disc as Back over the art (RoundIcon).
              style: IconButton.styleFrom(backgroundColor: AppColors.night.withValues(alpha: 0.55), minimumSize: const Size(44, 44)),
              onSelected: (value) => value == 'refresh' ? _load() : _command(value),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
                if (!_locked && ride?.state == RideState.active && ride!.joined) const PopupMenuItem(value: 'leave', child: Text('Leave ride')),
                if (!_locked && ride?.state == RideState.active && role.canManage) const PopupMenuItem(value: 'end', child: Text('End ride')),
              ],
            ),
          ]),
          bottom: ride == null ? const SizedBox.shrink() : _heroText(ride)),
        PosterSheet(child: Padding(padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.lgPlus, Space.lgPlus, Space.xxl),
          child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (ride == null && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading the ride…'),
            if (ride == null && _error != null) InlineState.forError(_error!, title: 'Ride could not be loaded', onRetry: _load),
            if (_offlineSince != null) Padding(padding: const EdgeInsets.only(bottom: Space.lg), child: OfflineCopyNotice(
              savedAt: _offlineSince!, onRetry: _load)),
            if (ride != null) ..._details(ride, role),
          ]),
        )))),
      ])),
      bottomNavigationBar: ride == null || ride.state == RideState.completed ? null : _ActionBar(child: _action(ride, role)),
    );
  }

  /// The sign, the name and "Sun, Jan 24 · 7:00 AM · Mountain Riders" over the hero (design pages 23, 25 and 26).
  Widget _heroText(Ride ride) {
    final when = switch (ride.state) {
      RideState.active => ride.startedAt == null ? 'Live now' : 'Riding since ${clockTime(ride.startedAt!)}',
      RideState.draft when !ride.scheduled => 'Starts when the group is ready',
      RideState.draft => rideWhen(ride.instant),
      RideState.completed => fullDay(ride.endedAt ?? ride.instant),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Wrap(spacing: Space.sm, runSpacing: Space.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
        RideSign(state: ride.state),
        // The rider's own part, said in words beside the sign.
        if (ride.state == RideState.active && ride.joined) const StatusChip(label: 'Joined', tone: ChipTone.live, icon: Icons.check)
        else if (ride.state == RideState.draft && ride.going) const StatusChip(label: 'Going', tone: ChipTone.brand, icon: Icons.check),
      ]),
      const SizedBox(height: Space.sm),
      Semantics(header: true, child: Text(ride.title, style: AppText.display.copyWith(color: Colors.white, height: 1.05), maxLines: 3,
        overflow: TextOverflow.ellipsis)),
      const SizedBox(height: Space.xs),
      Text([when, widget.community.name].join(' · '), style: context.type.caption.copyWith(color: Colors.white), maxLines: 2,
        overflow: TextOverflow.ellipsis),
    ]);
  }

  List<Widget> _details(Ride ride, CommunityRole role) {
    final count = ride.participantCount;
    final hasCount = count != null && (ride.state != RideState.draft || count > 0);
    return [
      SegmentTabs<_RideTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab), options: [
        (_RideTab.overview, 'Overview'),
        (_RideTab.participants, hasCount ? 'Participants ($count)' : 'Participants'),
        (_RideTab.route, 'Route'),
      ]),
      const SizedBox(height: Space.lg),
      ...switch (_tab) {
        _RideTab.overview => _overview(ride, role),
        _RideTab.participants => _participants(ride),
        _RideTab.route => _routeTab(),
      },
    ];
  }

  List<Widget> _routeStates() => [
    if (_route == null && _routeError == null) const InlineState(kind: StateKind.loading, title: 'Loading the route…'),
    if (_route == null && _routeError != null) InlineState.forError(_routeError!, title: 'Route could not be loaded', onRetry: _load),
  ];

  List<Widget> _overview(Ride ride, CommunityRole role) {
    final route = _route;
    final stops = route?.stops ?? const <RidePoint>[];
    final road = route?.road;
    // How far each stop is from the one before: along the saved road when there is one, in a straight line otherwise.
    double total = 0;
    final legs = <double>[];
    for (var i = 0; i < stops.length; i++) {
      final leg = i == 0 ? 0.0 : road != null ? road.legs[i - 1].km
          : directKm(stops[i - 1].latitude, stops[i - 1].longitude, stops[i].latitude, stops[i].longitude);
      legs.add(leg);
      total += leg;
    }
    return [
      if (ride.state == RideState.completed) ...[
        Container(
          padding: const EdgeInsets.all(Space.md),
          decoration: BoxDecoration(color: context.colors.surfaceMuted, borderRadius: BorderRadius.circular(Radii.button)),
          child: Semantics(container: true, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.flag_outlined, size: 20, color: context.colors.text),
            SizedBox(width: Space.md),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('This ride has finished', style: AppText.label),
              Text('Everyone who joined can still see its SOS history.', style: context.type.muted),
            ])),
          ])),
        ),
        const SizedBox(height: Space.xl),
      ],
      ..._formation(ride),
      SubHeading('The route', trailing: _canEditRoute
          ? TextButton(onPressed: _locked ? null : _editRoute, child: Text(route!.isEmpty ? 'Set the route' : 'Edit the route')) : null),
      const SizedBox(height: Space.sm),
      ..._routeStates(),
      if (route != null) Text(route.isEmpty ? 'No route saved yet'
          : [
              if (stops.length > 1) road != null ? '${km(total)} by road' : '${km(total)} between stops',
              switch (route.destination) {
                null => 'No destination yet', RidePoint(name: final name?) => 'To $name', _ => 'Destination set' },
            ].join(' · '), style: AppText.label.copyWith(fontSize: 14)),
      if (route != null && route.isEmpty) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(
        _canEditRoute ? 'Add a destination and breakpoints before you start.' : 'The leader has not set a route.',
        style: context.type.muted)),
      if (route != null && route.stops.isNotEmpty) ...[
        const SizedBox(height: Space.md),
        RouteLine(stops: [
          for (var i = 0; i < stops.length; i++)
            if (route.destination != null && i == stops.length - 1)
              RouteStopItem(name: stops[i].name ?? 'Destination', kind: StopKind.destination,
                detail: ['Destination', if (i > 0) '${km(legs[i])} ${road != null ? 'by road ' : ''}from stop $i'].join(' · '))
            else
              // The line begins at the first stop; every stop keeps its breakpoint number.
              RouteStopItem(name: stops[i].name ?? 'Stop ${i + 1}', kind: i == 0 ? StopKind.start : StopKind.breakpoint,
                detail: ['Breakpoint ${i + 1}', if (i > 0) '${km(legs[i])} ${road != null ? 'by road ' : ''}from stop $i'].join(' · ')),
        ]),
        const SizedBox(height: Space.sm),
        Text(road != null ? 'Distances follow the road for ${road.mode.label}.'
            : 'Distances are straight lines between stops, not road distances.', style: context.type.caption.copyWith(color: context.colors.textMuted)),
      ],
      const SizedBox(height: Space.xl),
      const SubHeading('Your Community'),
      const SizedBox(height: Space.md),
      Row(children: [
        ClubPatch(id: widget.community.id, size: 52),
        const SizedBox(width: Space.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.community.name, style: AppText.section.copyWith(fontSize: 20), maxLines: 2, overflow: TextOverflow.ellipsis),
          Row(children: [
            Flexible(child: Text('You are ${role == CommunityRole.member ? 'a Member' : 'the ${role.label}'}', style: context.type.muted,
              maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (role == CommunityRole.leader) const Padding(padding: EdgeInsets.only(left: Space.xs),
              child: Crown(semanticLabel: 'Leader')),
          ]),
        ])),
        RoundIcon(icon: Icons.groups_outlined, label: 'Back to ${widget.community.name}', onPressed: () => Navigator.of(context).pop()),
      ]),
      const SizedBox(height: Space.xl),
      const SubHeading('Ride Activity'),
      const SizedBox(height: Space.md),
      ..._activity(ride),
    ];
  }

  /// Design page 23's formation: who is going or joined, the Leader in front with the crown. It never shows positions.
  List<Widget> _formation(Ride ride) {
    final riders = _riders;
    final leader = riders?.plannedBy;
    final you = leader != null && leader.accountId == AuthScope.read(context).api.appAccountId;
    final count = ride.participantCount;
    final rider = count == 1 ? 'rider' : 'riders';
    final caption = [
      switch (ride.state) {
        RideState.draft => count == null || count == 0 ? 'Nobody is going yet.' : '$count going.',
        _ when count == null => null,
        _ => '$count $rider joined.',
      },
      if (leader != null && ride.state == RideState.draft) you ? 'You lead this ride.' : '${leader.name} leads this ride.',
      if (leader != null && ride.state == RideState.active) you ? 'You are leading.' : '${leader.name} is leading.',
    ].whereType<String>().join(' ');
    return [
      SubHeading('The formation', trailing: TextButton(onPressed: () => setState(() => _tab = _RideTab.participants),
        child: const Text('See all'))),
      const SizedBox(height: Space.sm),
      if (riders == null && _ridersError == null) const InlineState(kind: StateKind.loading, title: 'Loading who is riding…'),
      if (_ridersError != null && riders == null)
        InlineState.forError(_ridersError!, title: 'Riders could not be loaded', onRetry: _loadRiders),
      if (riders != null) FormationStrip(communityId: widget.community.id, riders: riders.participants, leader: leader,
        total: count),
      if ((riders != null || _ridersError != null) && caption.isNotEmpty) Padding(padding: const EdgeInsets.only(top: Space.sm),
        child: Text(caption, style: context.type.muted.copyWith(fontSize: 12))),
      const SizedBox(height: Space.xl),
    ];
  }

  List<Widget> _participants(Ride ride) {
    final riders = _riders;
    final me = AuthScope.read(context).api.appAccountId;
    final others = riders?.others ?? 0;
    return [
      if (riders == null && _ridersError == null) const InlineState(kind: StateKind.loading, title: 'Loading participants…'),
      if (_ridersError != null) InlineState.forError(_ridersError!, title: 'Participants could not be loaded', onRetry: _loadRiders),
      if (riders != null && riders.participants.isEmpty && others == 0) InlineState(icon: Icons.group_outlined,
        title: switch (ride.state) {
          RideState.draft => 'Nobody is going yet',
          RideState.active => 'Nobody is on the ride right now',
          RideState.completed => 'Nobody joined this ride',
        },
        message: switch (ride.state) {
          RideState.draft => "Riders who tap “I'm going” show up here. They join the ride once it starts.",
          RideState.active => 'Riders show up here as they join.',
          RideState.completed => null,
        }),
      for (final member in riders?.participants ?? const <Member>[])
        MemberRow(communityId: widget.community.id, member: member, you: member.accountId == me),
      if (riders != null && others > 0) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Text(
        ride.state == RideState.completed
            ? '$others more ${others == 1 ? 'rider' : 'riders'} took part who ${others == 1 ? 'is' : 'are'} no longer in this community.'
            : 'And $others more ${others == 1 ? 'rider' : 'riders'}.', style: context.type.muted)),
      if (riders != null && (riders.participants.isNotEmpty || others > 0)) Padding(padding: const EdgeInsets.only(top: Space.md),
        child: Text(switch (ride.state) {
          RideState.draft => 'Riders going to this ride, leaders first.',
          RideState.active => 'Riders on the ride now, leaders first.',
          RideState.completed => 'Everyone who joined this ride, leaders first.',
        },
          style: context.type.caption.copyWith(fontWeight: FontWeight.w400))),
    ];
  }

  List<Widget> _routeTab() {
    final route = _route;
    return [
      ..._routeStates(),
      if (route != null) RoutePreview(plan: route),
      if (route != null && !route.isEmpty) ...[
        const SizedBox(height: Space.md),
        Row(children: [
          _Legend(color: AppColors.brand, label: 'Breakpoint'),
          SizedBox(width: Space.lg),
          _Legend(color: AppColors.night, label: 'Destination'),
        ]),
        const SizedBox(height: Space.sm),
        Text(route.road != null ? 'Stops in saved order, joined by the road for ${route.road!.mode.label}.'
            : 'Stops in saved order, joined by straight lines.', style: context.type.caption),
      ],
      if (_canEditRoute) Padding(padding: const EdgeInsets.only(top: Space.lg), child: OutlinedButton.icon(onPressed: _locked ? null : _editRoute,
        icon: const Icon(Icons.edit_location_alt_outlined), label: Text(route!.isEmpty ? 'Set the route' : 'Edit the route'))),
      // Any rider can keep a route they liked, to plan a later ride on it (ADR-078).
      if (route != null && !route.isEmpty) Padding(padding: const EdgeInsets.only(top: Space.md), child: OutlinedButton.icon(
        onPressed: () => saveRouteForLater(context, route, suggested: _ride?.name ?? route.destination?.name),
        icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save route'))),
    ];
  }

  List<Widget> _activity(Ride ride) {
    final events = <(IconData, String, DateTime)>[
      (Icons.campaign_outlined, 'Ride planned', ride.createdAt),
      if (ride.scheduledFor != null) (Icons.calendar_today_outlined, 'Scheduled to start', ride.scheduledFor!),
      if (ride.startedAt != null) (Icons.play_circle_outline, 'Ride started', ride.startedAt!),
      if (ride.endedAt != null) (Icons.flag_outlined, 'Ride finished', ride.endedAt!),
      for (final sos in _emergencies ?? const <EmergencyRecord>[]) ...[
        (Icons.warning_amber_rounded, 'SOS raised', sos.triggeredAt),
        if (sos.resolvedAt != null) (Icons.check_circle_outline, 'SOS resolved', sos.resolvedAt!),
      ],
    ]..sort((a, b) => a.$3.compareTo(b.$3));
    return [
      for (final (icon, label, at) in events) Padding(padding: const EdgeInsets.only(bottom: Space.lg), child: Row(children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(
          color: icon == Icons.warning_amber_rounded ? context.colors.dangerBackground : context.colors.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
          child: Icon(icon, size: 22, color: icon == Icons.warning_amber_rounded ? AppColors.sos : AppColors.brand)),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: AppText.label),
          Text(rideWhen(at), style: context.type.muted),
        ])),
      ])),
      if (ride.state == RideState.completed && _emergencies != null && _emergencies!.isEmpty)
        Text('No SOS was raised on this ride.', style: context.type.muted),
      if (ride.state == RideState.completed && _emergenciesUnavailable)
        Text('The SOS record is only shown to riders who joined this ride.', style: context.type.muted),
    ];
  }

  /// "Can't make it" once the rider is going; before that "I'm going", which is quiet beside Start Ride (design page 27).
  Widget _goingButton(Ride ride, {bool quiet = false}) => ride.going
      ? OutlinedButton(onPressed: _locked ? null : () => _setGoing(false), child: const FittedBox(child: Text("Can't make it")))
      : FilledButton(onPressed: _locked ? null : () => _setGoing(true), style: quiet ? GButtons.quiet(context) : null,
          child: const FittedBox(child: Text("I'm going")));

  /// One strong action in every state. A finished ride has no bar: it says so in a note at the top (design page 26).
  Widget _action(Ride ride, CommunityRole role) {
    return switch (ride.state) {
      // Leaders and Co-leaders can say they are going too, beside starting the ride.
      RideState.draft when role.canManage => Row(children: [
        Expanded(child: _goingButton(ride, quiet: true)),
        const SizedBox(width: Space.md),
        Expanded(child: FilledButton(onPressed: _locked ? null : () => _command('start'), child: const FittedBox(child: Text('Start Ride')))),
      ]),
      RideState.draft => _goingButton(ride),
      RideState.active when !ride.joined => FilledButton(onPressed: _locked ? null : () => _command('join'), child: const Text('Join Ride')),
      RideState.active => FilledButton.icon(onPressed: _locked ? null : _openLive, icon: const Icon(Icons.navigation_outlined),
        label: const Text('Open Live Ride')),
      RideState.completed => const SizedBox.shrink(),
    };
  }
}

/// Design page 32: starting a ride asks first, with what is known about it. Only "Start Ride" pops true.
class StartRideSheet extends StatelessWidget {
  const StartRideSheet({super.key, required this.ride, required this.route});
  final Ride ride;
  final RoutePlan? route;

  @override
  Widget build(BuildContext context) {
    final count = ride.participantCount;
    final route = this.route;
    final stops = route?.stops ?? const <RidePoint>[];
    String? routeLine;
    if (route != null) {
      if (route.isEmpty) {
        routeLine = 'No route saved yet';
      } else {
        final road = route.road;
        double total = 0;
        for (var i = 1; i < stops.length; i++) {
          total += road != null ? road.legs[i - 1].km
              : directKm(stops[i - 1].latitude, stops[i - 1].longitude, stops[i].latitude, stops[i].longitude);
        }
        final n = route.breakpoints.length;
        routeLine = [
          'Route saved',
          if (stops.length > 1) road != null ? '${km(total)} by road' : '${km(total)} between stops',
          '$n ${n == 1 ? 'breakpoint' : 'breakpoints'}',
        ].join(', ');
      }
    }
    return SheetBody(children: [
      const SizedBox(height: Space.sm),
      const SheetTitle('Ready to roll out?'),
      const SizedBox(height: Space.sm),
      // v1's wording: the app does not know who will see it, so it claims no rider count here.
      Text('Starting makes ${ride.title} live for your community. Riders can then join, chat and use SOS.',
        style: AppText.body.copyWith(color: context.colors.textMuted)),
      const SizedBox(height: Space.lg),
      if (count != null && count > 0)
        InfoRow(icon: Icons.people_outline, text: '$count ${count == 1 ? 'rider said they are' : 'riders said they are'} going'),
      if (routeLine != null) InfoRow(icon: Icons.route_outlined, text: routeLine),
      const InfoRow(icon: Icons.location_on_outlined, text: 'Location stays off until each rider shares it'),
      const SizedBox(height: Space.sm),
      FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Start Ride')),
      const SizedBox(height: Space.sm),
      TextButton(onPressed: () => Navigator.of(context).pop(false), style: TextButton.styleFrom(foregroundColor: context.colors.textMuted,
        minimumSize: const Size.fromHeight(48)), child: const Text('Not yet')),
    ]);
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.colors.border))),
    child: SafeArea(top: false, child: Padding(
    padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.md, Space.lgPlus, Space.md),
    child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: SizedBox(width: double.infinity, child: child))),
  )));
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
    const SizedBox(width: Space.sm),
    Text(label, style: context.type.muted),
  ]);
}
