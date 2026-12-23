import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'common.dart';
import 'map_imagery.dart';
import 'motion.dart';
import 'place_search.dart';
import 'road_planner.dart';
import 'route_preview.dart';
import 'saved_routes.dart';

/// A route being edited: breakpoints in riding order and an optional destination, each with an optional place name.
/// The backend stores exactly this (no start point). A [RoadPlanner] finds the road between the stops.
class RouteDraft extends ChangeNotifier {
  RouteDraft({RidePoint? destination, List<RidePoint> breakpoints = const []}) : _breakpoints = [...breakpoints] {
    _destination = destination;
  }

  factory RouteDraft.from(RoutePlan plan) => RouteDraft(destination: plan.destination, breakpoints: plan.breakpoints);

  /// A practical cap for a group ride; the backend sets none.
  static const maxBreakpoints = 20;

  RidePoint? _destination;
  final List<RidePoint> _breakpoints;

  RidePoint? get destination => _destination;
  List<RidePoint> get breakpoints => List.unmodifiable(_breakpoints);
  bool get isEmpty => _destination == null && _breakpoints.isEmpty;
  bool get canAddBreakpoint => _breakpoints.length < maxBreakpoints;
  List<RidePoint> get stops => [..._breakpoints, ?_destination];

  /// Straight-line kilometres from the first stop through each stop in order.
  double get directKmTotal {
    final points = stops;
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += directKm(points[i - 1].latitude, points[i - 1].longitude, points[i].latitude, points[i].longitude);
    }
    return total;
  }

  bool sameAs(RoutePlan plan) {
    bool same(RidePoint? a, RidePoint? b) => a == null || b == null ? a == b
        : a.latitude == b.latitude && a.longitude == b.longitude && a.name == b.name;
    if (!same(_destination, plan.destination) || _breakpoints.length != plan.breakpoints.length) return false;
    for (var i = 0; i < _breakpoints.length; i++) {
      if (!same(_breakpoints[i], plan.breakpoints[i])) return false;
    }
    return true;
  }

  /// Replaces every stop at once, as when a saved route is used. Breakpoints past [maxBreakpoints] are left out.
  void replace({required RidePoint? destination, required List<RidePoint> breakpoints}) {
    _destination = destination;
    _breakpoints
      ..clear()
      ..addAll(breakpoints.take(maxBreakpoints));
    notifyListeners();
  }

  void addBreakpoint(RidePoint point) {
    if (!canAddBreakpoint) return;
    _breakpoints.add(point);
    notifyListeners();
  }

  void setDestination(RidePoint? point) {
    _destination = point;
    notifyListeners();
  }

  /// Gives breakpoint [index] a name, or removes its name when [name] is null.
  void nameBreakpoint(int index, String? name) {
    if (index < 0 || index >= _breakpoints.length) return;
    _breakpoints[index] = _breakpoints[index].named(name);
    notifyListeners();
  }

  /// Gives the destination a name, or removes its name when [name] is null.
  void nameDestination(String? name) {
    if (_destination == null) return;
    _destination = _destination!.named(name);
    notifyListeners();
  }

  void removeBreakpoint(int index) {
    _breakpoints.removeAt(index);
    notifyListeners();
  }

  void moveBreakpoint(int from, int to) {
    if (to < 0 || to >= _breakpoints.length) return;
    _breakpoints.insert(to, _breakpoints.removeAt(from));
    notifyListeners();
  }
}

enum RouteTarget { breakpoint, destination }

/// Reads "23.8103, 90.4125", "23.8103 90.4125" or a maps link that contains "@23.8103,90.4125".
RidePoint? parseCoordinates(String input) {
  final match = RegExp(r'(-?\d{1,3}(?:\.\d+)?)\s*[,\s]\s*(-?\d{1,3}(?:\.\d+)?)').firstMatch(input.trim());
  if (match == null) return null;
  final latitude = double.tryParse(match.group(1)!), longitude = double.tryParse(match.group(2)!);
  if (latitude == null || longitude == null || latitude.abs() > 90 || longitude.abs() > 180) return null;
  return roundedPoint(latitude, longitude);
}

/// Six decimal places (about 0.1 m) is far finer than a meeting point needs and keeps saved routes tidy.
RidePoint roundedPoint(double latitude, double longitude) {
  double round(double value) => (value * 1e6).roundToDouble() / 1e6;
  return RidePoint(round(latitude), round(longitude));
}

String coordinates(RidePoint point) => '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}';

/// The longest stop name the server keeps, in Unicode code points (ADR-069).
const stopNameMaxLength = 80;

/// [raw] as the server keeps a stop name, or null when nothing is left: control characters become spaces and the ends
/// are trimmed. The server also applies Unicode NFC, which writes ড়, ঢ় and য় as a letter and a nukta; writing them that
/// way here too means [String.runes] counts the length the server counts.
String? tidyStopName(String raw) {
  final tidy = raw.replaceAll(RegExp(r'[\p{Cc}\p{Cs}]', unicode: true), ' ')
      .replaceAll('\u09DC', '\u09A1\u09BC').replaceAll('\u09DD', '\u09A2\u09BC').replaceAll('\u09DF', '\u09AF\u09BC')
      .trim();
  return tidy.isEmpty ? null : tidy;
}

/// A place name from search as a stop name, cut to fit at a whole character with "…" when it is too long.
String? placeStopName(String raw) {
  final tidy = tidyStopName(raw);
  if (tidy == null || tidy.runes.length <= stopNameMaxLength) return tidy;
  final kept = StringBuffer();
  var length = 0;
  for (final character in tidy.characters) {
    length += character.runes.length;
    if (length > stopNameMaxLength - 1) break;
    kept.write(character);
  }
  return '${kept.toString().trimRight()}…';
}

/// Route planning body: what a search pick or map tap adds, place search and the map (or a plain canvas when the build
/// has no map key), coordinate entry and the ordered stop list. With a [road] planner, the lines and distances between
/// stops follow the road once it is found.
class RoutePlanner extends StatefulWidget {
  const RoutePlanner({super.key, required this.draft, this.enabled = true, this.initialTarget = RouteTarget.destination,
    this.search, this.road, this.offerSavedRoutes = false});
  final RouteDraft draft;
  final bool enabled;
  final RouteTarget initialTarget;

  /// Place search; by default the build's, which needs the map key.
  final PlaceSearch? search;

  /// Finds the road between [draft]'s stops. Without it, stops are joined by straight lines.
  final RoadPlanner? road;

  /// Whether to offer the rider's saved routes (ADR-078), which needs the signed-in app around it.
  final bool offerSavedRoutes;

  @override
  State<RoutePlanner> createState() => RoutePlannerState();
}

class RoutePlannerState extends State<RoutePlanner> {
  late RouteTarget _target = widget.initialTarget;
  PlaceSearch? _ownSearch;
  final _map = MapController();
  var _mapReady = false;

  set target(RouteTarget value) => setState(() => _target = value);

  PlaceSearch? get _search => widget.search ?? _ownSearch;

  @override
  void initState() {
    super.initState();
    if (widget.search == null) _ownSearch = PlaceSearch.fromBuild();
  }

  @override
  void dispose() {
    _ownSearch?.close();
    _map.dispose();
    super.dispose();
  }

  /// Where search ranks places from: the middle of the map, else the last stop, else Dhaka.
  RidePoint _near() {
    if (_mapReady) {
      final center = _map.camera.center;
      return RidePoint(center.latitude, center.longitude);
    }
    final stops = widget.draft.stops;
    return stops.isEmpty ? RidePoint(_TileMap.fallbackCenter.latitude, _TileMap.fallbackCenter.longitude) : stops.last;
  }

  void _picked(Place place) {
    _place(roundedPoint(place.point.latitude, place.point.longitude).named(placeStopName(place.name)));
    if (!_mapReady) return;
    // Unlike a tap, a search pick can be anywhere, so the map moves to show it with the other stops.
    final stops = widget.draft.stops.map((p) => LatLng(p.latitude, p.longitude)).toList();
    if (stops.length > 1) {
      _map.fitCamera(CameraFit.coordinates(coordinates: stops, padding: const EdgeInsets.all(48), maxZoom: 15));
    } else if (stops.length == 1) {
      _map.move(stops.single, 14);
    }
  }

  void _place(RidePoint point) {
    if (!widget.enabled) return;
    final draft = widget.draft;
    if (_target == RouteTarget.destination) {
      draft.setDestination(point);
      // After the destination, further taps most likely add stops on the way.
      if (draft.canAddBreakpoint) setState(() => _target = RouteTarget.breakpoint);
    } else if (draft.canAddBreakpoint) {
      draft.addBreakpoint(point);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('A ride can have up to ${RouteDraft.maxBreakpoints} breakpoints.')));
    }
  }

  Future<void> enterCoordinates() async {
    final point = await showModalBottomSheet<RidePoint>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, showDragHandle: true,
      backgroundColor: context.colors.surface, builder: (_) => _CoordinateSheet(target: _target));
    if (point != null && mounted) _place(point);
  }

  @override
  Widget build(BuildContext context) {
    final road = widget.road;
    return ListenableBuilder(listenable: Listenable.merge([widget.draft, ?road]), builder: (context, _) {
      final draft = widget.draft;
      final imagery = mapImagery;
      final search = _search;
      final legs = road?.legs ?? const <RoadLeg?>[];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(search != null && imagery != null ? 'Search or tap the map to add' : search != null ? 'Search or add by coordinates'
            : imagery != null ? 'Tap the map to add' : 'Add by coordinates', style: AppText.label),
        const SizedBox(height: Space.sm),
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: [
          for (final (target, label, icon) in [
            (RouteTarget.destination, 'Destination', Icons.flag_outlined),
            (RouteTarget.breakpoint, 'Breakpoint', Icons.add_location_alt_outlined),
          ])
            ChoiceChip(
              selected: _target == target,
              onSelected: widget.enabled && (target == RouteTarget.destination || draft.canAddBreakpoint) ? (_) => setState(() => _target = target) : null,
              avatar: Icon(icon, size: 18, color: _target == target ? context.colors.onInk : context.colors.text),
              label: Text(label),
              showCheckmark: false,
              // Design page 22: the chosen kind is ink, the other outlined.
              selectedColor: context.colors.ink,
              backgroundColor: context.colors.surface,
              side: BorderSide(color: _target == target ? context.colors.ink : context.colors.iconMuted),
              shape: const StadiumBorder(),
              labelStyle: TextStyle(fontFamily: AppText.sans, fontWeight: FontWeight.w700,
                color: _target == target ? context.colors.onInk : context.colors.text),
            ),
        ]),
        const SizedBox(height: Space.md),
        if (search != null) ...[
          PlaceSearchField(search: search, near: _near, onPicked: _picked, enabled: widget.enabled,
            hint: _target == RouteTarget.destination ? 'Search the destination' : 'Search a breakpoint'),
          const SizedBox(height: Space.md),
        ],
        if (imagery != null)
          _TileMap(draft: draft, legs: legs, imagery: imagery, controller: _map, onReady: () => _mapReady = true, onTap: _place)
        else
          RoutePreview(plan: RoutePlan(revision: 0, destination: draft.destination, breakpoints: draft.breakpoints, road: road?.road),
            height: 240, drawIn: true),
        const SizedBox(height: Space.sm),
        if (imagery != null) _RoadStatusLine(road: road)
        else Text('Map imagery is not set up in this build, so the canvas only shows your stops. Copy coordinates from any '
            'maps app, for example 23.8103, 90.4125.', style: context.type.caption),
        const SizedBox(height: Space.md),
        OutlinedButton.icon(onPressed: widget.enabled ? enterCoordinates : null, icon: const Icon(Icons.edit_location_alt_outlined),
          label: Text(_target == RouteTarget.destination ? 'Enter destination coordinates' : 'Enter breakpoint coordinates')),
        if (widget.offerSavedRoutes) ...[
          const SizedBox(height: Space.sm),
          OutlinedButton.icon(onPressed: widget.enabled ? () => useSavedRoute(context, draft, road) : null,
            icon: const Icon(Icons.bookmark_border), label: const Text('Use a saved route')),
        ],
        const SizedBox(height: Space.xl),
        RouteStopList(draft: draft, legs: legs, enabled: widget.enabled),
      ]);
    });
  }
}

/// What the lines between stops on the planning map show: the road once it is found, straight lines until then.
class _RoadStatusLine extends StatelessWidget {
  const _RoadStatusLine({required this.road});
  final RoadPlanner? road;

  @override
  Widget build(BuildContext context) {
    final road = this.road;
    if (road == null || !road.canFind) return Text('Stops are joined by straight lines in order.', style: context.type.caption);
    return switch (road.status) {
      RoadStatus.finding => Row(children: [
        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
        SizedBox(width: Space.sm),
        Expanded(child: Text('Finding the road between stops…', style: context.type.caption)),
      ]),
      RoadStatus.failed => Semantics(liveRegion: true, child: Row(children: [
        Expanded(child: Text('The road between some stops could not be found, so they are joined by straight lines.',
          style: context.type.caption.copyWith(color: context.colors.dangerText))),
        TextButton(onPressed: road.retry, child: const Text('Try again')),
      ])),
      RoadStatus.none || RoadStatus.ready => Text('Lines between stops follow the road for ${road.mode.label}.', style: context.type.caption),
    };
  }
}

/// Breakpoints in order with move and remove controls, then the destination. Tapping a stop names it. Each stop after the
/// first shows how far it is from the one before: along the road when its leg has one, in a straight line otherwise.
class RouteStopList extends StatelessWidget {
  const RouteStopList({super.key, required this.draft, this.legs = const [], this.enabled = true});
  final RouteDraft draft;

  /// The road of each leg, in order, or null for a leg without one.
  final List<RoadLeg?> legs;
  final bool enabled;

  Future<void> _name(BuildContext context, String title, String? name, ValueChanged<String?> apply) async {
    final result = await showModalBottomSheet<({String? name})>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, showDragHandle: true,
      backgroundColor: context.colors.surface, builder: (_) => _NameSheet(title: title, name: name));
    if (result != null) apply(result.name);
  }

  @override
  Widget build(BuildContext context) {
    final stops = draft.stops;
    final roads = [for (var i = 0; i + 1 < stops.length; i++) i < legs.length ? legs[i] : null];
    String leg(int i) => i == 0 ? ''
        : roads[i - 1] != null ? '\n${km(roads[i - 1]!.km)} by road from stop $i'
        : '\n${km(directKm(stops[i - 1].latitude, stops[i - 1].longitude, stops[i].latitude, stops[i].longitude))} from stop $i';
    final byRoad = roads.isNotEmpty && roads.every((road) => road != null);
    final breakpoints = draft.breakpoints;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: SubHeading('Stops (${stops.length})')),
        if (stops.length > 1) Flexible(child: Text(byRoad ? '${km(roads.fold(0.0, (total, road) => total + road!.km))} by road'
            : '${km(draft.directKmTotal)} straight-line', textAlign: TextAlign.end, style: AppText.figure.copyWith(fontSize: 20))),
      ]),
      const SizedBox(height: Space.sm),
      if (stops.isEmpty) Text('No stops yet. Set where the ride ends, then add breakpoints on the way.', style: context.type.muted),
      for (var i = 0; i < breakpoints.length; i++) _StopRow(
        badge: Text('${i + 1}', style: TextStyle(fontFamily: AppText.barlow, fontSize: 17, fontWeight: FontWeight.w700,
          color: context.colors.brandText)),
        color: context.colors.accentSoft,
        label: 'Breakpoint ${i + 1}',
        name: breakpoints[i].name,
        detail: '${coordinates(breakpoints[i])}${leg(i)}',
        onName: enabled ? () => _name(context, '${breakpoints[i].name == null ? 'Name' : 'Rename'} breakpoint ${i + 1}', breakpoints[i].name,
          (name) => draft.nameBreakpoint(i, name)) : null,
        actions: [
          IconButton(tooltip: 'Move breakpoint ${i + 1} earlier', onPressed: enabled && i > 0 ? () => draft.moveBreakpoint(i, i - 1) : null,
            icon: const Icon(Icons.keyboard_arrow_up)),
          IconButton(tooltip: 'Move breakpoint ${i + 1} later', onPressed: enabled && i < breakpoints.length - 1 ? () => draft.moveBreakpoint(i, i + 1) : null,
            icon: const Icon(Icons.keyboard_arrow_down)),
          IconButton(tooltip: 'Remove breakpoint ${i + 1}', onPressed: enabled ? () => draft.removeBreakpoint(i) : null,
            icon: const Icon(Icons.close)),
        ],
      ),
      if (draft.destination != null) _StopRow(
        badge: const Icon(Icons.flag_outlined, size: 18, color: Colors.white),
        color: AppColors.brand,
        label: 'Destination',
        name: draft.destination!.name,
        detail: '${coordinates(draft.destination!)}${leg(stops.length - 1)}',
        onName: enabled ? () => _name(context, '${draft.destination!.name == null ? 'Name' : 'Rename'} the destination',
          draft.destination!.name, draft.nameDestination) : null,
        actions: [
          IconButton(tooltip: 'Remove destination', onPressed: enabled ? () => draft.setDestination(null) : null, icon: const Icon(Icons.close)),
        ],
      ),
      if (stops.length > 1 && !byRoad) Padding(padding: const EdgeInsets.only(top: Space.sm), child: Text(
        roads.any((road) => road != null) ? 'Distances without "by road" are straight lines between stops.'
            : 'Distances are straight lines between stops, not road distances.', style: context.type.caption)),
    ]);
  }
}

/// One stop: its name (or "Breakpoint 2" until it has one) over its position, a tap target that names it, and actions.
class _StopRow extends StatelessWidget {
  const _StopRow({required this.badge, required this.color, required this.label, required this.name, required this.detail,
    required this.onName, required this.actions});
  final Widget badge;
  final Color color;
  final String label;
  final String? name;
  final String detail;
  final VoidCallback? onName;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final title = name ?? label;
    final caption = name == null ? detail : '$label · $detail';
    return Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: Row(children: [
      Container(width: 32, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: color, shape: BoxShape.circle), child: badge),
      const SizedBox(width: Space.sm),
      Expanded(child: Semantics(
        button: onName != null,
        label: '$title. $caption',
        hint: onName == null ? null : name == null ? 'Name this stop' : 'Rename this stop',
        onTap: onName,
        excludeSemantics: true,
        child: InkWell(
          onTap: onName,
          borderRadius: BorderRadius.circular(Radii.sm),
          child: Padding(padding: const EdgeInsets.all(Space.xs), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(title, style: AppText.label, maxLines: 2, overflow: TextOverflow.ellipsis)),
              if (onName != null) Padding(padding: EdgeInsets.only(left: Space.xs),
                child: Icon(Icons.edit_outlined, size: 14, color: context.colors.iconMuted)),
            ]),
            Text(caption, style: context.type.caption),
          ])),
        ),
      )),
      ...actions,
    ]));
  }
}

/// Names a stop. Pops with the new name, `(name: null)` to remove it, or nothing when dismissed.
class _NameSheet extends StatefulWidget {
  const _NameSheet({required this.title, required this.name});
  final String title;
  final String? name;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _input = TextEditingController(text: widget.name);
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    final name = tidyStopName(_input.text);
    if (name != null && name.runes.length > stopNameMaxLength) {
      setState(() => _error = 'Keep the name to $stopNameMaxLength characters.');
      return;
    }
    Navigator.of(context).pop<({String? name})>((name: name));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: Text(widget.title, style: AppText.section)),
      const SizedBox(height: Space.xs),
      Text('Riders see this name in Ride Details and during the ride.', style: context.type.muted),
      const SizedBox(height: Space.lg),
      TextField(controller: _input, autofocus: true, textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done, onSubmitted: (_) => _submit(),
        decoration: InputDecoration(labelText: 'Name', hintText: 'e.g. Riverside Cafe', errorText: _error)),
      const SizedBox(height: Space.xl),
      FilledButton(onPressed: _submit, child: const Text('Save name')),
      if (widget.name != null) Padding(padding: const EdgeInsets.only(top: Space.sm), child: TextButton(
        onPressed: () => Navigator.of(context).pop<({String? name})>((name: null)), child: const Text('Remove name'))),
    ]),
  );
}

/// Interactive map on Geoapify's light style, only built when the build has a map key. A leg with its road found follows
/// the road in a solid line; the others are dotted straight lines.
class _TileMap extends StatelessWidget {
  const _TileMap({required this.draft, required this.legs, required this.imagery, required this.controller, required this.onReady,
    required this.onTap});
  final RouteDraft draft;
  final List<RoadLeg?> legs;
  final MapImagery imagery;
  final MapController controller;
  final VoidCallback onReady;
  final ValueChanged<RidePoint> onTap;

  // Dhaka, the launch market, when there is nothing to centre on.
  static const fallbackCenter = LatLng(23.8103, 90.4125);

  @override
  Widget build(BuildContext context) {
    LatLng at(RidePoint p) => LatLng(p.latitude, p.longitude);
    final stops = draft.stops.map(at).toList();
    final breakpoints = draft.breakpoints;
    // A tap here needs a position, which assistive technology cannot give: screen reader users add stops with
    // "Enter coordinates" instead, so the map itself is left out of the semantics tree.
    return Semantics(
      label: 'Route map with ${draft.breakpoints.length} breakpoints${draft.destination == null ? '' : ' and a destination'}. '
          'Use Enter coordinates to add a stop. ${MapImagery.credit}',
      child: ClipRRect(borderRadius: BorderRadius.circular(Radii.card), child: SizedBox(height: 320, child: ExcludeSemantics(child: FlutterMap(
        mapController: controller,
        options: MapOptions(
          onMapReady: onReady,
          initialCenter: stops.isEmpty ? fallbackCenter : stops.first,
          initialZoom: stops.isEmpty ? 7 : 11,
          minZoom: 3,
          maxZoom: 18,
          // The cap keeps stops that sit on top of each other from zooming in without limit.
          initialCameraFit: stops.length > 1 ? CameraFit.coordinates(coordinates: stops, padding: const EdgeInsets.all(48), maxZoom: 15) : null,
          backgroundColor: context.colors.surfaceMuted,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onTap: (_, point) => onTap(roundedPoint(point.latitude, point.longitude)),
        ),
        children: [
          mapTileLayer(context, imagery, MapStyle.light),
          // The route draws itself (page 76) once the road lookup returns, and again when a stop moves.
          if (stops.length > 1) PlayOnce(trigger: routeDrawKey(draft.stops, legs), duration: Motion.routeDraw,
            curve: Curves.easeInOutCubic, builder: (context, t) {
              final road = [for (var i = 0; i + 1 < stops.length; i++) i < legs.length && legs[i] != null];
              final lines = [
                for (var i = 0; i + 1 < stops.length; i++)
                  road[i] ? [for (final point in legs[i]!.points) at(point)] : [stops[i], stops[i + 1]],
              ];
              final drawn = drawnPart(lines, t, distance: (a, b) => math.sqrt(math.pow(a.latitude - b.latitude, 2) +
                math.pow((a.longitude - b.longitude) * math.cos(a.latitude * math.pi / 180), 2)),
                lerp: (a, b, f) => LatLng(a.latitude + (b.latitude - a.latitude) * f, a.longitude + (b.longitude - a.longitude) * f));
              return PolylineLayer(polylines: [
                for (var i = 0; i < drawn.length; i++)
                  if (drawn[i].length > 1)
                    if (road[i])
                      Polyline(points: drawn[i], color: AppColors.brand, strokeWidth: 5,
                        borderColor: Colors.white, borderStrokeWidth: 2, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round)
                    else
                      Polyline(points: drawn[i], color: AppColors.brand, strokeWidth: 4,
                        pattern: StrokePattern.dotted(spacingFactor: 2)),
              ]);
            }),
          MarkerLayer(markers: [
            // Numbered rings for breakpoints and an ink pin for the destination (design page 22).
            for (var i = 0; i < breakpoints.length; i++) Marker(point: at(breakpoints[i]), width: 32, height: 32, child: _Pin(
              color: context.colors.surface, ring: AppColors.brand,
              child: Text('${i + 1}', style: TextStyle(fontFamily: AppText.barlow, fontSize: 16, fontWeight: FontWeight.w700,
                color: context.colors.brandText)))),
            if (draft.destination != null) Marker(point: at(draft.destination!), width: 36, height: 36,
              child: const _Pin(color: AppColors.night, child: Icon(Icons.flag, size: 18, color: Colors.white))),
          ]),
          const MapCredits(dark: false),
        ],
      )))),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.color, required this.child, this.ring = Colors.white});
  final Color color;
  final Color ring;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: ring, width: 3),
      boxShadow: const [BoxShadow(color: AppColors.shadowSoft, blurRadius: 6, offset: Offset(0, 2))]),
    child: child);
}

class _CoordinateSheet extends StatefulWidget {
  const _CoordinateSheet({required this.target});
  final RouteTarget target;

  @override
  State<_CoordinateSheet> createState() => _CoordinateSheetState();
}

class _CoordinateSheetState extends State<_CoordinateSheet> {
  final _input = TextEditingController();
  final _name = TextEditingController();
  String? _error;
  String? _nameError;

  @override
  void dispose() {
    _input.dispose();
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final point = parseCoordinates(_input.text);
    final name = tidyStopName(_name.text);
    setState(() {
      _error = point == null ? 'Enter latitude and longitude, for example 23.8103, 90.4125.' : null;
      _nameError = name != null && name.runes.length > stopNameMaxLength ? 'Keep the name to $stopNameMaxLength characters.' : null;
    });
    if (point == null || _nameError != null) return;
    Navigator.of(context).pop(point.named(name));
  }

  @override
  Widget build(BuildContext context) {
    final destination = widget.target == RouteTarget.destination;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(header: true, child: Text(destination ? 'Destination' : 'Breakpoint', style: AppText.section)),
        const SizedBox(height: Space.xs),
        Text('Paste coordinates or a maps link that contains them.', style: context.type.muted),
        const SizedBox(height: Space.lg),
        TextField(controller: _input, autofocus: true, autocorrect: false, textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: 'Latitude, longitude', hintText: '23.8103, 90.4125', errorText: _error)),
        const SizedBox(height: Space.md),
        TextField(controller: _name, textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done, onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: 'Name (optional)', hintText: 'e.g. Riverside Cafe', errorText: _nameError)),
        const SizedBox(height: Space.xl),
        FilledButton(onPressed: _submit, child: Text(destination ? 'Set destination' : 'Add breakpoint')),
      ]),
    );
  }
}
