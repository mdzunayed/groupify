import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// A community's rides, with ride creation for a Leader or Co-leader.
/// Opening it with a `rideId` goes straight to that ride.
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, required this.community, this.rideId, this.startCreating = false});
  final Community community;
  final String? rideId;
  final bool startCreating;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  CommunityRole? _role;
  List<Ride>? _rides;
  ApiException? _error;
  bool _loading = true;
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
    setState(() { _loading = true; _error = null; });
    try {
      final result = await AuthScope.read(context).api.rides(widget.community.id);
      if (mounted) setState(() { _role = result.role; _rides = result.rides.items; _loading = false; });
    } on ApiException catch (error) {
      if (mounted) setState(() { _error = error; _loading = false; });
    }
  }

  Future<void> _openRide(String rideId) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RideScreen(community: widget.community, rideId: rideId)));
    if (mounted) _load();
  }

  Future<void> _createRide() async {
    final id = await showModalBottomSheet<String>(context: context, isScrollControlled: true, showDragHandle: true,
      backgroundColor: AppColors.surface, builder: (_) => _CreateRideSheet(community: widget.community));
    if (id != null && mounted) await _openRide(id);
  }

  @override
  Widget build(BuildContext context) {
    final role = _role ?? widget.community.role;
    final rides = _rides;
    return Scaffold(body: PageBody(onRefresh: _load, children: [
      ScreenTitle(widget.community.name, onBack: () => Navigator.of(context).pop()),
      ClipRRect(borderRadius: BorderRadius.circular(Radii.xl), child: Stack(children: [
        Artwork(seed: widget.community.id, width: double.infinity, height: 140, radius: 0),
        Positioned(left: Space.md, bottom: Space.md, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
          child: Text('You are ${role == CommunityRole.member ? 'a member' : 'the ${role.label}'}', style: AppText.caption.copyWith(color: AppColors.text)),
        )),
      ])),
      if (role.canManage) FilledButton.icon(onPressed: _createRide, icon: const Icon(Icons.add), label: const Text('Plan a ride')),
      Semantics(header: true, child: const Text('Rides', style: AppText.section)),
      if (_loading && rides == null) const InlineState(kind: StateKind.loading, title: 'Loading rides…'),
      if (_error != null && rides == null) InlineState(kind: StateKind.error, title: 'Rides could not be loaded', message: _error!.message,
        actionLabel: 'Retry', onAction: _load),
      if (rides != null && rides.isEmpty) InlineState(icon: Icons.calendar_today_outlined, title: 'No rides yet',
        message: role.canManage ? 'Plan the first ride for your group.' : 'Your leaders have not planned a ride yet.'),
      if (rides != null)
        for (final ride in rides) OutlineCard(onTap: () => _openRide(ride.id), semanticLabel: '${ride.title}, ${rideWhen(ride.instant)}', child: Row(children: [
          Artwork(seed: ride.id, ride: true, width: 72, height: 72),
          const SizedBox(width: Space.lg),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ride.title, style: AppText.title),
            Text(rideWhen(ride.instant), style: AppText.muted),
            const SizedBox(height: Space.xs),
            _StatusPill(ride: ride),
          ])),
          const Icon(Icons.chevron_right, color: AppColors.iconMuted),
        ])),
    ]));
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.ride});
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

class _CreateRideSheet extends StatefulWidget {
  const _CreateRideSheet({required this.community});
  final Community community;

  @override
  State<_CreateRideSheet> createState() => _CreateRideSheetState();
}

class _CreateRideSheetState extends State<_CreateRideSheet> {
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

/// Ride details with the role- and state-dependent action (join, leave, start, end).
class RideScreen extends StatefulWidget {
  const RideScreen({super.key, required this.community, required this.rideId});
  final Community community;
  final String rideId;

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  Ride? _ride;
  CommunityRole? _role;
  ApiException? _error;
  bool _busy = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final result = await AuthScope.read(context).api.ride(widget.community.id, widget.rideId);
      if (mounted) setState(() { _ride = result.ride; _role = result.role; });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _command(String action) async {
    if (action == 'end') {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('End this ride?'),
        content: const Text('Ending the ride closes participation and adds it to ride history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep riding')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('End ride')),
        ]));
      if (confirmed != true || !mounted) return;
    }
    final api = AuthScope.read(context).api;
    setState(() => _busy = true);
    try {
      await api.rideCommand(widget.community.id, widget.rideId, action);
    } on ApiException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${error.message} Refresh to see the ride’s current state.')));
    }
    if (!mounted) return;
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final role = _role ?? widget.community.role;
    Widget? action;
    if (ride != null) {
      action = switch (ride.state) {
        RideState.draft when role.canManage => FilledButton(onPressed: _busy ? null : () => _command('start'), child: const Text('Start Ride')),
        RideState.draft => const InlineState(icon: Icons.schedule, title: 'Waiting for the leader', message: 'You can join once the ride starts.'),
        RideState.active when !ride.joined => FilledButton(onPressed: _busy ? null : () => _command('join'), child: const Text('Join Ride')),
        RideState.active => OutlinedButton(onPressed: _busy ? null : () => _command('leave'), child: const Text('Leave ride')),
        RideState.completed => null,
      };
    }
    return Scaffold(body: PageBody(onRefresh: _load, children: [
      ScreenTitle('Ride details', onBack: () => Navigator.of(context).pop()),
      if (ride == null && _error == null) const InlineState(kind: StateKind.loading, title: 'Loading the ride…'),
      if (_error != null && ride == null) InlineState(kind: StateKind.error, title: 'Ride could not be loaded', message: _error!.message,
        actionLabel: 'Retry', onAction: _load),
      if (ride != null) ...[
        Artwork(seed: ride.id, ride: true, width: double.infinity, height: 180, radius: Radii.xl),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(ride.title, style: AppText.display.copyWith(fontSize: 26))),
          const SizedBox(height: Space.xs),
          Text(rideWhen(ride.instant), style: AppText.muted),
          const SizedBox(height: Space.sm),
          Row(children: [
            _StatusPill(ride: ride),
            const SizedBox(width: Space.sm),
            Flexible(child: Text(widget.community.name, style: AppText.muted, overflow: TextOverflow.ellipsis)),
          ]),
        ]),
        if (ride.state == RideState.active && ride.joined) const InlineState(icon: Icons.sensors, title: 'Live tools are next',
          message: 'Map, push-to-talk, chat and SOS arrive in the next Flutter step.'),
        ?action,
        if (ride.state == RideState.active && role.canManage)
          TextButton(onPressed: _busy ? null : () => _command('end'), style: TextButton.styleFrom(foregroundColor: AppColors.dangerText),
            child: const Text('End ride')),
      ],
    ]));
  }
}
