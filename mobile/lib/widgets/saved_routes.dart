import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import 'motion.dart';
import 'common.dart';
import 'road_planner.dart';
import 'route_editor.dart';
import 'sheets.dart';

/// The most routes a rider keeps (ADR-078); the server refuses one more.
const savedRouteLimit = 50;

/// "3 stops · 42 km by road", or the straight-line distance between the stops when the route was saved without the road.
String savedRouteSummary(SavedRoute route) {
  final stops = route.stops;
  final count = '${stops.length} stop${stops.length == 1 ? '' : 's'}';
  if (stops.length < 2) return count;
  final road = route.road;
  if (road != null) return '$count · ${km(road.km)} by road';
  var direct = 0.0;
  for (var i = 1; i < stops.length; i++) {
    direct += directKm(stops[i - 1].latitude, stops[i - 1].longitude, stops[i].latitude, stops[i].longitude);
  }
  return '$count · ${km(direct)} between stops';
}

/// Asks for a name and saves [route] to the rider's saved routes, then says how it went. [suggested] fills the name in.
Future<void> saveRouteForLater(BuildContext context, RoutePlan route, {String? suggested}) async {
  final api = AuthScope.read(context).api;
  final messenger = ScaffoldMessenger.of(context);
  final name = await showModalBottomSheet<String>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, showDragHandle: true,
    backgroundColor: context.colors.surface, builder: (_) => _RouteNameSheet(name: suggested));
  if (name == null) return;
  try {
    await api.saveRouteForLater(name, destination: route.destination, breakpoints: route.breakpoints, road: route.road);
    messenger.showSnackBar(SnackBar(content: Text('Saved "$name" to your routes. Find it in Profile › Saved Routes.')));
  } on ApiException catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(error.kind == ApiFailure.conflict
        ? 'You already keep $savedRouteLimit routes. Delete one in Profile › Saved Routes first.'
        : error.message)));
  }
}

/// Lets the rider pick one of their saved routes and puts its stops, and its road when it has one, in [draft]. Stops
/// already there are replaced, after the rider agrees.
Future<void> useSavedRoute(BuildContext context, RouteDraft draft, RoadPlanner? road) async {
  final route = await showModalBottomSheet<SavedRoute>(context: context, sheetAnimationStyle: Motion.sheetFor(context), isScrollControlled: true, showDragHandle: true,
    backgroundColor: context.colors.surface, builder: (_) => const _SavedRoutePicker());
  if (route == null || !context.mounted) return;
  if (!draft.isEmpty) {
    // Design page 30: say exactly what goes before clearing it.
    final n = draft.breakpoints.length;
    final cleared = [
      if (n == 1) 'the breakpoint' else if (n > 1) 'the $n breakpoints',
      if (draft.destination != null) 'the destination',
    ].join(' and ');
    final replace = await showConfirmSheet(context, title: 'Replace the stops you set?',
      message: '"${route.name}" has its own stops. Using it clears $cleared you set.',
      confirmLabel: 'Replace', cancelLabel: 'Keep my stops');
    if (!replace) return;
  }
  draft.replace(destination: route.destination, breakpoints: route.breakpoints);
  road?.adopt(route.road);
}

class _RouteNameSheet extends StatefulWidget {
  const _RouteNameSheet({this.name});
  final String? name;

  @override
  State<_RouteNameSheet> createState() => _RouteNameSheetState();
}

class _RouteNameSheetState extends State<_RouteNameSheet> {
  late final _input = TextEditingController(text: widget.name);
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    // A route name follows the stop name rule (ADR-069).
    final name = tidyStopName(_input.text);
    if (name == null) {
      setState(() => _error = 'Give the route a name.');
    } else if (name.runes.length > stopNameMaxLength) {
      setState(() => _error = 'Keep the name to $stopNameMaxLength characters.');
    } else {
      Navigator.of(context).pop(name);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: const Text('Save route', style: AppText.section)),
      const SizedBox(height: Space.xs),
      Text('Only you see your saved routes. Use one when you plan a ride.', style: context.type.muted),
      const SizedBox(height: Space.lg),
      TextField(controller: _input, autofocus: true, textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done, onSubmitted: (_) => _submit(),
        decoration: InputDecoration(labelText: 'Route name', hintText: 'e.g. Sunday Hills Loop', errorText: _error)),
      const SizedBox(height: Space.xl),
      FilledButton(onPressed: _submit, child: const Text('Save route')),
    ]),
  );
}

class _SavedRoutePicker extends StatefulWidget {
  const _SavedRoutePicker();

  @override
  State<_SavedRoutePicker> createState() => _SavedRoutePickerState();
}

class _SavedRoutePickerState extends State<_SavedRoutePicker> {
  List<SavedRoute>? _routes;
  ApiException? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) { _started = true; _load(); }
  }

  Future<void> _load() async {
    final api = AuthScope.read(context).api;
    setState(() => _error = null);
    try {
      final routes = await api.savedRoutes();
      if (mounted) setState(() => _routes = routes);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final routes = _routes;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl), children: [
        Semantics(header: true, child: const Text('Use a saved route', style: AppText.section)),
        const SizedBox(height: Space.md),
        if (_error != null)
          InlineState(kind: StateKind.error, title: 'Saved routes could not be loaded', message: _error!.message, actionLabel: 'Retry', onAction: _load)
        else if (routes == null)
          const InlineState(kind: StateKind.loading, title: 'Loading your saved routes…')
        else if (routes.isEmpty)
          const InlineState(icon: Icons.bookmark_border, title: 'No saved routes yet',
            message: 'Open a ride, go to its Route tab and tap Save route to keep it for later.')
        else
          for (final route in routes) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: OutlineCard(
            onTap: () => Navigator.of(context).pop(route),
            semanticLabel: '${route.name}, ${savedRouteSummary(route)}',
            child: Row(children: [
              const Icon(Icons.bookmark, color: AppColors.brand),
              const SizedBox(width: Space.md),
              Expanded(child: ExcludeSemantics(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(route.name, style: AppText.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(savedRouteSummary(route), style: context.type.caption),
              ]))),
              Icon(Icons.chevron_right, color: context.colors.iconMuted),
            ]))),
      ]),
    );
  }
}
