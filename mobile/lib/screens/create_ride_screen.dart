import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ride_art.dart';
import '../widgets/road_sign.dart';
import '../widgets/route_line.dart';
import '../widgets/map_imagery.dart';
import '../widgets/road_planner.dart';
import '../widgets/route_editor.dart';
import '../widgets/saved_routes.dart';

enum _CreateTab { details, route }

/// The ride [CreateRideScreen] created and the community it belongs to.
typedef CreatedRide = ({Community community, String rideId});

/// Create Ride (design page 21), with route planning. Only Leaders and Co-leaders reach it. Pops with a [CreatedRide].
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
    final choice = await showModalBottomSheet<bool>(context: context, showDragHandle: true, backgroundColor: context.colors.surface,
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
    final picked = await showModalBottomSheet<Community>(context: context, showDragHandle: true, backgroundColor: context.colors.surface,
      isScrollControlled: true, builder: (context) => SafeArea(child: ListView(shrinkWrap: true, children: [
        const Padding(padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.sm), child: Text('Plan the ride in', style: AppText.title)),
        for (final community in widget.communities) ListTile(
          leading: ClubPatch(id: community.id, size: 40),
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
      body: ListView(padding: EdgeInsets.fromLTRB(Space.lgPlus, top + Space.sm, Space.lgPlus, Space.xxl), children: [
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ScreenTitle('Create Ride', onBack: () => Navigator.of(context).maybePop()),
            const SizedBox(height: Space.md),
            SegmentTabs<_CreateTab>(value: _tab, onChanged: (tab) => setState(() => _tab = tab),
              options: const [(_CreateTab.details, 'Ride Details'), (_CreateTab.route, 'Route')]),
            const SizedBox(height: Space.lg),
            if (_tab == _CreateTab.details) ..._details() else RoutePlanner(key: _planner, draft: _draft, road: _road, enabled: !_busy, offerSavedRoutes: true),
          ],
        ))),
      ]),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.colors.border))),
        child: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.lgPlus, Space.md, Space.lgPlus, Space.md),
        child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: Semantics(liveRegion: true,
              child: Text(_error!, style: context.type.muted.copyWith(color: context.colors.dangerText)))),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? (_rideId == null ? 'Creating…' : 'Saving the route…')
                : _routeFailed ? 'Save the route again' : _uncertain ? 'Retry' : 'Create Ride')),
            if (_routeFailed && !_busy) TextButton(onPressed: () => Navigator.of(context).pop<CreatedRide>((community: _community, rideId: _rideId!)),
              child: const Text('Open the ride without a route')),
          ],
        ))),
      ))),
    );
  }

  /// What the poster shows while the form is filled in: the ride as it would be created, not yet saved.
  Ride get _preview => Ride(id: 'preview', communityId: _community.id, scheduled: !_startNow && _when != null,
    scheduledFor: _startNow ? null : _when, name: _title.text.trim().isEmpty ? null : _title.text.trim(), state: RideState.draft,
    createdAt: DateTime.now(), startedAt: null, endedAt: null, joined: false);

  List<Widget> _details() {
    final hasRoute = !_draft.isEmpty;
    final breakpoints = _draft.breakpoints;
    final title = _title.text.trim();
    return [
      // The poster follows the title and date as they are filled in (design page 21). It repeats the fields, so screen
      // readers skip it.
      ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(Radii.card), child: SizedBox(height: 96, child: Stack(children: [
        Positioned.fill(child: RideArt(seed: _community.id)),
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,
          end: Alignment.bottomCenter, colors: [Colors.transparent, AppColors.nightGlass])))),
        Positioned(left: Space.md, top: Space.sm, child: RidePlate(ride: _preview, size: 40)),
        Positioned(left: Space.md, right: Space.md, bottom: Space.sm, child: Text(title.isEmpty ? 'Your ride' : title, maxLines: 1,
          overflow: TextOverflow.ellipsis, style: AppText.section.copyWith(fontSize: 22, color: Colors.white))),
      ])))),
      const SizedBox(height: Space.lg),
      const _Label('Community'),
      _FieldButton(icon: Icons.people_outline, text: _community.name, detail: 'You are ${_community.role == CommunityRole.leader ? 'a' : 'the'} ${_community.role.label}',
        onTap: widget.communities.length > 1 && !_locked ? _chooseCommunity : null,
        trailing: widget.communities.length > 1 ? Icons.chevron_right : null),
      const SizedBox(height: Space.lg),
      const _Label('Ride title'),
      TextField(controller: _title, enabled: !_locked, textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(hintText: 'e.g. Valley Explorer Ride', errorText: _titleError,
          prefixIcon: const Icon(Icons.edit_outlined, size: 20))),
      const SizedBox(height: Space.lg),
      const _Label('Ride type'),
      Row(children: [
        for (final (type, icon) in [(RiderType.motorcycle, Icons.two_wheeler), (RiderType.bicycle, Icons.pedal_bike)]) ...[
          if (type == RiderType.bicycle) const SizedBox(width: Space.md),
          Expanded(child: _TypeCard(label: type.label, icon: icon, selected: _type == type,
            onTap: _locked ? null : () { setState(() => _type = type); _road.mode = RoadMode.of(type); _changed(); })),
        ],
      ]),
      const SizedBox(height: Space.lg),
      const _Label('Rolls out'),
      _FieldButton(icon: Icons.calendar_today_outlined, onTap: _locked ? null : _chooseTime, trailing: Icons.chevron_right,
        text: _startNow ? 'When the group is ready' : _when == null ? 'Choose date & time' : rideWhen(_when!), placeholder: !_startNow && _when == null),
      if (_timeError != null) Padding(padding: const EdgeInsets.only(top: Space.sm, left: Space.md),
        child: Text(_timeError!, style: context.type.caption.copyWith(color: context.colors.dangerText))),
      const SizedBox(height: Space.lg),
      Row(children: [
        const Expanded(child: _Label('Route')),
        Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: TextButton(onPressed: _busy ? null : () async {
          await useSavedRoute(context, _draft, _road);
          if (mounted) setState(() {});
        }, child: const Text('Use a saved route'))),
      ]),
      Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(color: context.colors.surface, borderRadius: BorderRadius.circular(Radii.card),
          border: Border.all(color: context.colors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!hasRoute) _FieldButton(icon: Icons.location_on_outlined, trailing: Icons.chevron_right, onTap: () => _openRoute(),
            text: mapImagery != null ? 'Set Route on Map' : 'Set Route')
          else ...[
            Row(children: [
              Expanded(child: Text([
                switch (_draft.destination) {
                  null => 'No destination yet', RidePoint(name: final name?) => 'To $name', _ => 'Destination set' },
                if (breakpoints.isNotEmpty) '${breakpoints.length} breakpoint${breakpoints.length == 1 ? '' : 's'}',
              ].join(' · '), style: AppText.label.copyWith(fontSize: 14))),
              TextButton(onPressed: () => _openRoute(), child: const Text('Edit')),
            ]),
            if (_draft.stops.length > 1) Text(switch (_road.road) {
              final road? => '${km(road.km)} by road',
              null => '${km(_draft.directKmTotal)} in straight lines between stops',
            }, style: context.type.muted.copyWith(fontSize: 12)),
            const SizedBox(height: Space.md),
            RouteLine(dense: true, stops: [
              for (var i = 0; i < breakpoints.length; i++)
                RouteStopItem(name: breakpoints[i].name ?? coordinates(breakpoints[i]), detail: 'Breakpoint ${i + 1}',
                  kind: i == 0 ? StopKind.start : StopKind.breakpoint,
                  trailing: IconButton(tooltip: 'Remove breakpoint ${i + 1}', visualDensity: VisualDensity.compact,
                    onPressed: _busy ? null : () => setState(() => _draft.removeBreakpoint(i)),
                    icon: Icon(Icons.close, size: 20, color: context.colors.iconMuted))),
              if (_draft.destination case final destination?)
                RouteStopItem(name: destination.name ?? coordinates(destination), detail: 'Destination', kind: StopKind.destination),
            ]),
          ],
          if (_draft.canAddBreakpoint) ...[
            const SizedBox(height: Space.md),
            _DashedButton(label: 'Add Breakpoint', onTap: _busy ? null
                : () => _openRoute(target: RouteTarget.breakpoint, enterCoordinates: mapImagery == null)),
          ],
        ]),
      ),
    ];
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: Space.sm),
    child: Text(text, style: AppText.label.copyWith(fontSize: 13)));
}

/// A white, bordered, field-shaped button (Community, Rolls out, Set Route on Map).
class _FieldButton extends StatelessWidget {
  const _FieldButton({required this.icon, required this.text, required this.onTap, this.trailing, this.placeholder = false, this.detail});
  final IconData icon;
  final String text;
  final String? detail;
  final VoidCallback? onTap;
  final IconData? trailing;
  final bool placeholder;

  @override
  Widget build(BuildContext context) => Semantics(button: onTap != null, enabled: onTap != null, child: Material(
    color: context.colors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field), side: BorderSide(color: context.colors.iconMuted)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 56), child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
      child: Row(children: [
        Icon(icon, size: 20, color: context.colors.text),
        const SizedBox(width: Space.md),
        Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: AppText.body.copyWith(color: placeholder ? context.colors.textMuted : context.colors.text)),
          if (detail != null) Text(detail!, style: context.type.muted.copyWith(fontSize: 12)),
        ])),
        if (trailing != null) Icon(trailing, color: context.colors.iconMuted),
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
    final color = selected ? context.colors.brandText : context.colors.text;
    return Semantics(selected: selected, button: true, child: Material(
      color: selected ? context.colors.accentSoft : context.colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.field),
        side: BorderSide(color: selected ? AppColors.brand : context.colors.iconMuted, width: selected ? 2 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 56), child: Row(
        mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: color),
          const SizedBox(width: Space.sm),
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: AppText.label.copyWith(fontSize: 14, color: color))),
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
  Widget build(BuildContext context) => Semantics(button: true, label: label, excludeSemantics: true, child: Material(
    color: context.colors.accentSoft, borderRadius: BorderRadius.circular(Radii.button), clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: CustomPaint(
      foregroundPainter: const DashedBorder(color: AppColors.brand, radius: Radii.button),
      child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.add, size: 20, color: context.colors.brandText),
        const SizedBox(width: Space.sm),
        Text(label, style: AppText.label.copyWith(fontSize: 14, color: context.colors.brandText)),
      ])),
    )),
  ));
}
