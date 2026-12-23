import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/member_avatar.dart';
import '../widgets/route_preview.dart';
import '../widgets/saved_routes.dart';
import 'live_ride_screen.dart';
import 'route_edit_screen.dart';

enum _RideTab { overview, participants, route }

/// 09 · Ride Details, with the action that fits the rider's role and the ride's state.
class RideScreen extends StatefulWidget {
  const RideScreen({super.key, required this.community, required this.rideId});
  final Community community;
  final String rideId;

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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    setState(() { _error = null; _routeError = null; });
    try {
      final result = await api.ride(widget.community.id, widget.rideId);
      if (!mounted) return;
      setState(() { _ride = result.ride; _role = result.role; });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
      return;
    }
    await _loadRiders();
    try {
      final route = await api.route(widget.community.id, widget.rideId);
      if (mounted) setState(() => _route = route);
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
      builder: (_) => LiveRideScreen(community: widget.community, rideId: widget.rideId)));
    if (!mounted) return;
    if (exit != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(exit == LiveRideExit.left ? 'You left the ride.' : 'The ride has ended.')));
    }
    await _load();
  }

  Future<void> _command(String action) async {
    if (action == 'leave') {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Leave this ride?'),
        content: const Text('You can join again while it is live.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(context, true), style: TextButton.styleFrom(foregroundColor: AppColors.dangerText),
            child: const Text('Leave ride')),
        ]));
      if (confirmed != true || !mounted) return;
    }
    if (action == 'end') {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('End this ride?'),
        content: const Text('Ending the ride closes participation and adds it to ride history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep riding')),
          TextButton(onPressed: () => Navigator.pop(context, true), style: TextButton.styleFrom(foregroundColor: AppColors.dangerText),
            child: const Text('End ride')),
        ]));
      if (confirmed != true || !mounted) return;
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
      body: RefreshIndicator(onRefresh: _load, child: ListView(padding: EdgeInsets.zero, children: [
        HeroHeader(seed: widget.rideId, height: 230, onBack: () => Navigator.of(context).pop(), menu: PopupMenuButton<String>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert, color: AppColors.text),
          style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.85), minimumSize: const Size(48, 48)),
          onSelected: (value) => value == 'refresh' ? _load() : _command(value),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
            if (ride?.state == RideState.active && ride!.joined) const PopupMenuItem(value: 'leave', child: Text('Leave ride')),
            if (ride?.state == RideState.active && role.canManage) const PopupMenuItem(value: 'end', child: Text('End ride')),
          ],
        )),
        Padding(padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xxl), child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (ride == null && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading the ride…'),
            if (ride == null && _error != null) InlineState(kind: StateKind.error, title: 'Ride could not be loaded', message: _error!.message,
              actionLabel: 'Retry', onAction: _load),
            if (ride != null) ..._details(ride, role),
          ]),
        ))),
      ])),
      bottomNavigationBar: ride == null ? null : _ActionBar(child: _action(ride, role)),
    );
  }

  List<Widget> _details(Ride ride, CommunityRole role) {
    // The dot is the live green only while the ride is live; text stays at its readable colour.
    final (statusLabel, statusColor, live) = switch (ride.state) {
      RideState.active when ride.joined => ('Going', AppColors.successText, true),
      RideState.active => ('Live now', AppColors.successText, true),
      RideState.draft when ride.going => ('Going', AppColors.successText, false),
      RideState.draft => ('Planned', AppColors.brand, false),
      RideState.completed => ('Completed', AppColors.textMuted, false),
    };
    // "Going · 18 participants" as in the design; on a planned ride the participants are the riders going. With nobody
    // going yet, it names its community.
    final count = ride.participantCount;
    final hasCount = count != null && (ride.state != RideState.draft || count > 0);
    final who = hasCount ? '$count ${count == 1 ? 'participant' : 'participants'}' : widget.community.name;
    return [
      Semantics(header: true, child: Text(ride.title, style: AppText.display.copyWith(fontSize: 30))),
      const SizedBox(height: Space.xs),
      Text([
        if (ride.state == RideState.draft && !ride.scheduled) 'Starts when the group is ready' else rideWhen(ride.instant),
        if (ride.vehicleType != null) '${ride.vehicleType!.label} ride',
      ].join(' · '), style: AppText.body.copyWith(color: AppColors.textMuted)),
      const SizedBox(height: Space.xs),
      Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: live ? AppColors.live : statusColor,
          shape: BoxShape.circle)),
        const SizedBox(width: Space.sm),
        Text(statusLabel, style: AppText.label.copyWith(color: statusColor, fontSize: 16)),
        Flexible(child: Text(' · $who', style: AppText.body.copyWith(color: AppColors.textMuted), overflow: TextOverflow.ellipsis)),
      ]),
      const SizedBox(height: Space.xl),
      SegmentTabs<_RideTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab), options: [
        (_RideTab.overview, 'Overview'),
        (_RideTab.participants, hasCount ? 'Participants ($count)' : 'Participants'),
        (_RideTab.route, 'Route'),
      ]),
      const SizedBox(height: Space.xl),
      ...switch (_tab) {
        _RideTab.overview => _overview(ride, role),
        _RideTab.participants => _participants(ride),
        _RideTab.route => _routeTab(),
      },
    ];
  }

  List<Widget> _routeStates() => [
    if (_route == null && _routeError == null) const InlineState(kind: StateKind.loading, title: 'Loading the route…'),
    if (_route == null && _routeError != null) InlineState(kind: StateKind.error, title: 'Route could not be loaded', message: _routeError!.message,
      actionLabel: 'Retry', onAction: _load),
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
      ..._leader(),
      const SubHeading('Route'),
      const SizedBox(height: Space.sm),
      ..._routeStates(),
      if (route != null) Row(children: [
        const Icon(Icons.route_outlined, color: AppColors.brand),
        const SizedBox(width: Space.md),
        Expanded(child: Text(route.isEmpty ? 'No route saved yet'
            : [
                if (stops.length > 1) road != null ? '${km(total)} by road' : '${km(total)} between stops',
                switch (route.destination) {
                  null => 'No destination yet', RidePoint(name: final name?) => 'To $name', _ => 'Destination set' },
              ].join(' · '), style: AppText.body)),
      ]),
      if (route != null && route.isEmpty) Padding(padding: const EdgeInsets.only(top: Space.xs), child: Text(
        _canEditRoute ? 'Add a destination and breakpoints before you start.' : 'The leader has not set a route.',
        style: AppText.muted)),
      if (_canEditRoute) Padding(padding: const EdgeInsets.only(top: Space.md), child: OutlinedButton.icon(onPressed: _busy ? null : _editRoute,
        icon: const Icon(Icons.edit_location_alt_outlined), label: Text(route!.isEmpty ? 'Set the route' : 'Edit the route'))),
      if (route != null && route.stops.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.symmetric(vertical: Space.lg), child: Divider(height: 1, color: AppColors.border)),
        SubHeading('Breakpoints (${route.breakpoints.length})'),
        const SizedBox(height: Space.sm),
        for (var i = 0; i < stops.length; i++) Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: Text(
          '${route.destination != null && i == stops.length - 1
              ? (stops[i].name == null ? 'Destination' : 'Destination: ${stops[i].name}')
              : '${i + 1}. ${stops[i].name ?? 'Stop ${i + 1}'}'}${i == 0 ? '' : ' (${km(legs[i])} ${road != null ? 'by road ' : ''}from stop $i)'}',
          style: AppText.body)),
        const SizedBox(height: Space.xs),
        Text(road != null ? 'Distances follow the road for ${road.mode.label}.'
            : 'Distances are straight lines between stops, not road distances.', style: AppText.caption),
      ],
      const Padding(padding: EdgeInsets.symmetric(vertical: Space.lg), child: Divider(height: 1, color: AppColors.border)),
      const SubHeading('Your Community'),
      const SizedBox(height: Space.md),
      Row(children: [
        ClipOval(child: Artwork(seed: widget.community.id, width: 64, height: 64, radius: 0)),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.community.name, style: AppText.title.copyWith(fontSize: 18), maxLines: 1, overflow: TextOverflow.ellipsis),
          Row(children: [
            Flexible(child: Text('You are ${role == CommunityRole.member ? 'a Member' : 'the ${role.label}'}', style: AppText.muted,
              maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (role == CommunityRole.leader) const Padding(padding: EdgeInsets.only(left: Space.xs),
              child: Crown(semanticLabel: 'Leader')),
          ]),
        ])),
        RoundIcon(icon: Icons.groups_outlined, label: 'Back to ${widget.community.name}', onPressed: () => Navigator.of(context).pop()),
      ]),
      const Padding(padding: EdgeInsets.symmetric(vertical: Space.lg), child: Divider(height: 1, color: AppColors.border)),
      const SubHeading('Ride Activity'),
      const SizedBox(height: Space.md),
      ..._activity(ride),
    ];
  }

  /// Design 09's Ride Leader: the member who planned the ride. Calling them is not part of rides (D8).
  List<Widget> _leader() {
    final leader = _riders?.plannedBy;
    if (leader == null) return const [];
    final you = leader.accountId == AuthScope.read(context).api.appAccountId;
    return [
      const SubHeading('Ride Leader'),
      const SizedBox(height: Space.md),
      Semantics(container: true, label: '${leader.name}${you ? ', you' : ''}, Ride Leader', child: ExcludeSemantics(child: Row(children: [
        MemberAvatar(communityId: widget.community.id, member: leader, radius: 32),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(you ? '${leader.name} (you)' : leader.name, style: AppText.title.copyWith(fontSize: 18),
              maxLines: 1, overflow: TextOverflow.ellipsis)),
            const Padding(padding: EdgeInsets.only(left: Space.xs), child: Crown()),
          ]),
          const Text('Ride Leader', style: AppText.muted),
        ])),
      ]))),
      const Padding(padding: EdgeInsets.symmetric(vertical: Space.lg), child: Divider(height: 1, color: AppColors.border)),
    ];
  }

  List<Widget> _participants(Ride ride) {
    final riders = _riders;
    final me = AuthScope.read(context).api.appAccountId;
    final others = riders?.others ?? 0;
    return [
      if (riders == null && _ridersError == null) const InlineState(kind: StateKind.loading, title: 'Loading participants…'),
      if (_ridersError != null) InlineState(kind: StateKind.error, title: 'Participants could not be loaded', message: _ridersError!.message,
        actionLabel: 'Retry', onAction: _loadRiders),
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
            : 'And $others more ${others == 1 ? 'rider' : 'riders'}.', style: AppText.muted)),
      if (riders != null && (riders.participants.isNotEmpty || others > 0)) Padding(padding: const EdgeInsets.only(top: Space.md),
        child: Text(switch (ride.state) {
          RideState.draft => 'Riders going to this ride, leaders first.',
          RideState.active => 'Riders on the ride now, leaders first.',
          RideState.completed => 'Everyone who joined this ride, leaders first.',
        },
          style: AppText.caption.copyWith(fontWeight: FontWeight.w400))),
    ];
  }

  List<Widget> _routeTab() {
    final route = _route;
    return [
      ..._routeStates(),
      if (route != null) RoutePreview(plan: route),
      if (route != null && !route.isEmpty) ...[
        const SizedBox(height: Space.md),
        const Row(children: [
          _Legend(color: AppColors.brand, label: 'Breakpoint'),
          SizedBox(width: Space.lg),
          _Legend(color: AppColors.text, label: 'Destination'),
        ]),
        const SizedBox(height: Space.sm),
        Text(route.road != null ? 'Stops in saved order, joined by the road for ${route.road!.mode.label}.'
            : 'Stops in saved order, joined by straight lines.', style: AppText.caption),
      ],
      if (_canEditRoute) Padding(padding: const EdgeInsets.only(top: Space.lg), child: OutlinedButton.icon(onPressed: _busy ? null : _editRoute,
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
          color: icon == Icons.warning_amber_rounded ? AppColors.dangerBackground : AppColors.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
          child: Icon(icon, size: 22, color: icon == Icons.warning_amber_rounded ? AppColors.sos : AppColors.brand)),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: AppText.label),
          Text(rideWhen(at), style: AppText.muted),
        ])),
      ])),
      if (ride.state == RideState.completed && _emergencies != null && _emergencies!.isEmpty)
        const Text('No SOS was raised on this ride.', style: AppText.muted),
      if (ride.state == RideState.completed && _emergenciesUnavailable)
        const Text('The SOS record is only shown to riders who joined this ride.', style: AppText.muted),
    ];
  }

  /// "I'm going", or "Can't make it" once the rider is going.
  Widget _goingButton(Ride ride) => ride.going
      ? OutlinedButton.icon(onPressed: _busy ? null : () => _setGoing(false), icon: const Icon(Icons.close),
          label: const FittedBox(child: Text("Can't make it")))
      : FilledButton.icon(onPressed: _busy ? null : () => _setGoing(true), icon: const Icon(Icons.check),
          label: const FittedBox(child: Text("I'm going")));

  Widget _action(Ride ride, CommunityRole role) {
    return switch (ride.state) {
      // Leaders and Co-leaders can say they are going too, beside starting the ride.
      RideState.draft when role.canManage => Row(children: [
        Expanded(child: _goingButton(ride)),
        const SizedBox(width: Space.md),
        Expanded(child: FilledButton(onPressed: _busy ? null : () => _command('start'), child: const Text('Start Ride'))),
      ]),
      RideState.draft => _goingButton(ride),
      RideState.active when !ride.joined => FilledButton(onPressed: _busy ? null : () => _command('join'), child: const Text('Join Ride')),
      RideState.active => FilledButton.icon(onPressed: _busy ? null : _openLive, icon: const Icon(Icons.navigation_outlined),
        label: const Text('Open Live Ride')),
      RideState.completed => const OutlinedButton(onPressed: null, child: Text('This ride has finished')),
    };
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(top: false, child: Padding(
    padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
    child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: SizedBox(width: double.infinity, child: child))),
  ));
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
    const SizedBox(width: Space.sm),
    Text(label, style: AppText.muted),
  ]);
}
