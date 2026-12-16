import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/map_imagery.dart';
import '../widgets/road_planner.dart';
import '../widgets/route_editor.dart';
import '../widgets/saved_routes.dart';

enum _CreateTab { details, route }

/// The ride [CreateRideScreen] created and the community it belongs to.
typedef CreatedRide = ({Community community, String rideId});

/// 08 · Create Ride, with route planning. Only Leaders and Co-leaders reach it. Pops with a [CreatedRide].
class CreateRideScreen extends StatefulWidget {
  const CreateRideScreen({super.key, required this.communities, required this.initial});

  /// Communities where the rider can plan rides. A picker shows when there is more than one.
  final List<Community> communities;
  final Community initial;

  @override
  State<CreateRideScreen> createState() => _CreateRideScreenState();
}

class _CreateRideScreenState extends State<CreateRideScreen> {
  final _title = TextEditingController();
  final _draft = RouteDraft();
  late final _road = RoadPlanner(draft: _draft, mode: RoadMode.of(_type));
  final _planner = GlobalKey<RoutePlannerState>();
  _CreateTab _tab = _CreateTab.details;
  late Community _community = widget.initial;
  RiderType _type = RiderType.motorcycle;
  bool _startNow = false;
  DateTime? _when;

  String? _titleError;
  String? _timeError;
  String? _error;
  bool _busy = false;

  /// Kept while a creation outcome is unknown, so a retry cannot create a second ride.
  String? _key;
  bool _uncertain = false;
  String? _rideId;
  bool _routeFailed = false;

  bool get _locked => _busy || _uncertain || _rideId != null;

  @override
  void initState() {
    super.initState();
    _title.addListener(_changed);
    // The Details tab shows the route's length, which follows the road once it is found.
    _road.addListener(_roadChanged);
  }

  @override
  void dispose() {
    _title.dispose();
    _road.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _roadChanged() {
    if (mounted) setState(() {});
  }

  /// Any change to what would be created needs a new request key.
  void _changed() {
    if (!_uncertain && _rideId == null) _key = null;
    if (_titleError != null) setState(() => _titleError = null);
  }

  Future<void> _chooseTime() async {
    final choice = await showModalBottomSheet<bool>(context: context, showDragHandle: true, backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.only(bottom: Space.lg), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Semantics(header: true, child: const Padding(padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.sm),
          child: Align(alignment: Alignment.centerLeft, child: Text('When does the ride start?', style: AppText.title)))),
        ListTile(leading: const Icon(Icons.calendar_today_outlined, color: AppColors.brand), title: const Text('Pick a date and time'),
          onTap: () => Navigator.pop(context, false)),
        ListTile(leading: const Icon(Icons.bolt_outlined, color: AppColors.brand), title: const Text('When the group is ready'),
          subtitle: const Text('The ride is created now and starts when you press Start Ride.'), onTap: () => Navigator.pop(context, true)),
      ]))));
    if (choice == null || !mounted) return;
    if (choice) {
      setState(() { _startNow = true; _when = null; _timeError = null; });
      _changed();
      return;
    }
    final now = DateTime.now();
    final initial = _when ?? DateTime(now.year, now.month, now.day + 1, 7);
    final date = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)), initialDate: initial.isBefore(now) ? now : initial);
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time == null || !mounted) return;
    setState(() { _startNow = false; _when = DateTime(date.year, date.month, date.day, time.hour, time.minute); _timeError = null; });
    _changed();
  }

  Future<void> _chooseCommunity() async {
    final picked = await showModalBottomSheet<Community>(context: context, showDragHandle: true, backgroundColor: AppColors.surface,
      isScrollControlled: true, builder: (context) => SafeArea(child: ListView(shrinkWrap: true, children: [
        const Padding(padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.sm), child: Text('Plan the ride in', style: AppText.title)),
        for (final community in widget.communities) ListTile(
          leading: ClipRRect(borderRadius: BorderRadius.circular(Radii.sm), child: Artwork(seed: community.id, width: 40, height: 40, radius: 0)),
          title: Text(community.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('You are the ${community.role.label}'),
          trailing: community.id == _community.id ? const Icon(Icons.check, color: AppColors.brand) : null,
          onTap: () => Navigator.pop(context, community)),
      ])));
    if (picked != null && mounted) {
      setState(() => _community = picked);
      _changed();
    }
  }

  void _openRoute({RouteTarget target = RouteTarget.destination, bool enterCoordinates = false}) {
    setState(() => _tab = _CreateTab.route);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _planner.currentState?.target = target;
      if (enterCoordinates) _planner.currentState?.enterCoordinates();
    });
  }

  bool _validate() {
    final title = _title.text.trim();
    final titleError = title.isEmpty ? 'Give the ride a title.' : title.runes.length > 80 ? 'Keep the title to 80 characters.' : null;
    final timeError = !_startNow && _when == null ? 'Choose when the ride starts.'
        : !_startNow && !_when!.isAfter(DateTime.now().add(const Duration(minutes: 1))) ? 'Choose a time in the future.' : null;
    setState(() { _titleError = titleError; _timeError = timeError; });
    if (titleError != null || timeError != null) setState(() => _tab = _CreateTab.details);
    return titleError == null && timeError == null;
  }

  Future<void> _submit() async {
    if (_rideId == null && !_validate()) return;
    final api = AuthScope.read(context).api;
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _error = null; });
    if (_rideId == null) {
      _key ??= newRequestKey();
      try {
        _rideId = await api.createRide(_community.id, scheduledFor: _startNow ? null : _when, title: _title.text.trim(), vehicleType: _type, key: _key!);
      } on ApiException catch (error) {
        if (!mounted) return;
        // A lost answer may still have created the ride: keep the key and the form so the retry is the same request.
        final uncertain = error.kind == ApiFailure.network || error.kind == ApiFailure.unavailable || error.kind == ApiFailure.protocol;
        setState(() {
          _busy = false;
          _uncertain = uncertain;
          if (!uncertain) _key = null;
          _error = switch (error.kind) {
            ApiFailure.invalid => 'Check the title and choose a start time in the future.',
            ApiFailure.forbidden => 'Only a Leader or Co-leader of ${_community.name} can plan rides.',
            _ when uncertain => '${error.message} Retry sends the same request, so it cannot create the ride twice.',
            _ => error.message,
          };
        });
        return;
      }
    }
    if (!_draft.isEmpty) {
      // The road is saved with the stops when it is found in time; without it, riders see straight lines between stops.
      await _road.settle().timeout(const Duration(seconds: 30), onTimeout: () {});
      if (!mounted) return;
      final road = _road.road;
      try {
        final saved = await api.route(_community.id, _rideId!);
        if (!_draft.sameAs(saved) || !(road?.sameAs(saved.road) ?? saved.road == null)) {
          await api.saveRoute(_community.id, _rideId!, expectedRevision: saved.revision, destination: _draft.destination,
            breakpoints: _draft.breakpoints, road: road);
        }
      } on ApiException catch (error) {
        if (!mounted) return;
        setState(() { _busy = false; _routeFailed = true; _error = 'The ride was created, but its route was not saved. ${error.message}'; });
        return;
      }
    }
    if (mounted) navigator.pop<CreatedRide>((community: _community, rideId: _rideId!));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: ListView(padding: EdgeInsets.fromLTRB(Space.xl, top + Space.md, Space.xl, Space.xxl), children: [
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Back', iconSize: 28,
                icon: const Icon(Icons.arrow_back, color: AppColors.text)),
              const SizedBox(width: Space.sm),
              Expanded(child: Semantics(header: true, child: Text('Create Ride', style: AppText.display.copyWith(fontSize: 30)))),
            ]),
            const SizedBox(height: Space.xl),
            SegmentTabs<_CreateTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab),
              options: const [(_CreateTab.details, 'Ride Details'), (_CreateTab.route, 'Route')]),
            const SizedBox(height: Space.xl),
            if (_tab == _CreateTab.details) ..._details() else RoutePlanner(key: _planner, draft: _draft, road: _road, enabled: !_busy, offerSavedRoutes: true),
          ],
        ))),
      ]),
      bottomNavigationBar: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
        child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: Semantics(liveRegion: true,
              child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? (_rideId == null ? 'Creating…' : 'Saving the route…')
                : _routeFailed ? 'Save the route again' : _uncertain ? 'Retry' : 'Create Ride')),
            if (_routeFailed && !_busy) TextButton(onPressed: () => Navigator.of(context).pop<CreatedRide>((community: _community, rideId: _rideId!)),
              child: const Text('Open the ride without a route')),
          ],
        ))),
      )),
    );
  }

  List<Widget> _details() {
    final hasRoute = !_draft.isEmpty;
    final breakpoints = _draft.breakpoints;
    return [
      if (widget.communities.length > 1) ...[
        const _Label('Community'),
        _FieldButton(icon: Icons.groups_outlined, text: _community.name, onTap: _locked ? null : _chooseCommunity, trailing: Icons.expand_more),
        const SizedBox(height: Space.xl),
      ],
      const _Label('Ride Title'),
      TextField(controller: _title, enabled: !_locked, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.done,
        style: AppText.body.copyWith(fontSize: 17),
        decoration: InputDecoration(hintText: 'e.g. Valley Explorer Ride', errorText: _titleError, fillColor: AppColors.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: 20),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.xl), borderSide: const BorderSide(color: AppColors.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.xl), borderSide: const BorderSide(color: AppColors.border)),
          disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.xl), borderSide: const BorderSide(color: AppColors.border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.xl), borderSide: const BorderSide(color: AppColors.brand, width: 2)))),
      const SizedBox(height: Space.xl),
      const _Label('Ride Type'),
      Row(children: [
        for (final (type, icon) in [(RiderType.motorcycle, Icons.two_wheeler), (RiderType.bicycle, Icons.pedal_bike)]) ...[
          if (type == RiderType.bicycle) const SizedBox(width: Space.md),
          Expanded(child: _TypeCard(label: type.label, icon: icon, selected: _type == type,
            onTap: _locked ? null : () { setState(() => _type = type); _road.mode = RoadMode.of(type); _changed(); })),
        ],
      ]),
      const SizedBox(height: Space.xl),
      const _Label('Date & Time'),
      _FieldButton(icon: Icons.calendar_today_outlined, onTap: _locked ? null : _chooseTime,
        text: _startNow ? 'When the group is ready' : _when == null ? 'Choose date & time' : rideWhen(_when!), placeholder: !_startNow && _when == null),
      if (_timeError != null) Padding(padding: const EdgeInsets.only(top: Space.sm, left: Space.xl),
        child: Text(_timeError!, style: AppText.caption.copyWith(color: AppColors.dangerText))),
      const SizedBox(height: Space.xl),
      const _Label('Route'),
      _FieldButton(icon: Icons.location_on_outlined, trailing: Icons.chevron_right, onTap: () => _openRoute(),
        text: !hasRoute ? (mapImagery != null ? 'Set Route on Map' : 'Set Route')
            : [
                switch (_draft.destination) {
                  null => 'No destination yet', RidePoint(name: final name?) => 'To $name', _ => 'Destination set' },
                if (breakpoints.isNotEmpty) '${breakpoints.length} breakpoint${breakpoints.length == 1 ? '' : 's'}',
              ].join(' · '),
        detail: _draft.stops.length <= 1 ? null : switch (_road.road) {
          final road? => '${km(road.km)} by road',
          null => '${km(_draft.directKmTotal)} in straight lines between stops',
        }),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _busy ? null : () async {
        await useSavedRoute(context, _draft, _road);
        if (mounted) setState(() {});
      }, icon: const Icon(Icons.bookmark_border), label: const Text('Use a saved route'))),
      const SizedBox(height: Space.xl),
      Text.rich(const TextSpan(text: 'Breakpoints ', style: AppText.title, children: [
        TextSpan(text: '(Optional)', style: TextStyle(fontWeight: FontWeight.w400, color: AppColors.textMuted)),
      ])),
      const SizedBox(height: Space.md),
      for (var i = 0; i < breakpoints.length; i++) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: Row(children: [
        Container(width: 28, height: 28, alignment: Alignment.center, decoration: const BoxDecoration(color: AppColors.brand, shape: BoxShape.circle),
          child: Text('${i + 1}', style: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700, color: Colors.white))),
        const SizedBox(width: Space.md),
        Expanded(child: Text(breakpoints[i].name ?? 'Breakpoint ${i + 1} · ${coordinates(breakpoints[i])}', style: AppText.body,
          maxLines: 2, overflow: TextOverflow.ellipsis)),
        IconButton(tooltip: 'Remove breakpoint ${i + 1}', onPressed: _busy ? null : () => setState(() => _draft.removeBreakpoint(i)),
          icon: const Icon(Icons.close, color: AppColors.iconMuted)),
      ])),
      if (_draft.canAddBreakpoint) _DashedButton(label: 'Add Breakpoint', onTap: _busy ? null
          : () => _openRoute(target: RouteTarget.breakpoint, enterCoordinates: mapImagery == null)),
    ];
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: Space.md), child: Text(text, style: AppText.title));
}

/// A white, bordered, field-shaped button (Date & Time, Set Route on Map).
class _FieldButton extends StatelessWidget {
  const _FieldButton({required this.icon, required this.text, required this.onTap, this.trailing, this.placeholder = false, this.detail});
  final IconData icon;
  final String text;
  final String? detail;
  final VoidCallback? onTap;
  final IconData? trailing;
  final bool placeholder;

  @override
  Widget build(BuildContext context) => Semantics(button: true, enabled: onTap != null, child: Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl), side: const BorderSide(color: AppColors.border)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 64), child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
      child: Row(children: [
        Icon(icon, color: AppColors.brand),
        const SizedBox(width: Space.lg),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: AppText.body.copyWith(fontSize: 17, color: placeholder ? AppColors.textMuted : AppColors.text)),
          if (detail != null) Text(detail!, style: AppText.caption),
        ])),
        if (trailing != null) Icon(trailing, color: AppColors.iconMuted),
      ]),
    ))),
  ));
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brand : AppColors.text;
    return Semantics(selected: selected, button: true, child: Material(
      color: selected ? AppColors.accentSoft : AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl),
        side: BorderSide(color: selected ? AppColors.brand : AppColors.border, width: selected ? 2 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: SizedBox(height: 64, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: color),
        const SizedBox(width: Space.sm),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: 'Montserrat', fontSize: 17, fontWeight: FontWeight.w600, color: color))),
      ]))),
    ));
  }
}

/// The design's dashed "+ Add Breakpoint" box.
class _DashedButton extends StatelessWidget {
  const _DashedButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(button: true, label: label, excludeSemantics: true, child: CustomPaint(
    painter: _DashedBorder(),
    child: Material(color: AppColors.accentSoft.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(Radii.xl), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: SizedBox(height: 64, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.add, color: AppColors.brand),
        const SizedBox(width: Space.sm),
        Text(label, style: const TextStyle(fontFamily: 'Montserrat', fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.brand)),
      ])))),
  ));
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.brand..strokeWidth = 1.5..style = PaintingStyle.stroke;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Radii.xl)));
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder oldDelegate) => false;
}
