import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/route_preview.dart';
import '../widgets/saved_routes.dart';

/// The rider's saved routes (ADR-078), newest first, each with its stops drawn and a way to delete it. They are used
/// when planning a ride.
class SavedRoutesScreen extends StatefulWidget {
  const SavedRoutesScreen({super.key});

  @override
  State<SavedRoutesScreen> createState() => _SavedRoutesScreenState();
}

class _SavedRoutesScreenState extends State<SavedRoutesScreen> {
  List<SavedRoute>? _routes;
  ApiException? _error;
  final _deleting = <String>{};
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

  Future<void> _delete(SavedRoute route) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Delete this route?'),
      content: Text('"${route.name}" is removed from your saved routes. Rides already planned on it keep their route.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), style: GButtons.outlinedText(context), child: const Text('Keep')),
        TextButton(onPressed: () => Navigator.pop(context, true), style: GButtons.dangerText(context), child: const Text('Delete')),
      ]));
    if (confirmed != true || !mounted) return;
    final api = AuthScope.read(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _deleting.add(route.id));
    try {
      await api.deleteSavedRoute(route.id);
      if (mounted) setState(() => _routes = [for (final r in _routes ?? const <SavedRoute>[]) if (r.id != route.id) r]);
    } on ApiException catch (error) {
      // Already gone, as when it was deleted on another phone: the list just catches up.
      if (error.kind == ApiFailure.notFound) {
        if (mounted) setState(() => _routes = [for (final r in _routes ?? const <SavedRoute>[]) if (r.id != route.id) r]);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _deleting.remove(route.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final routes = _routes;
    return Scaffold(body: PageBody(onRefresh: _load, children: [
      ScreenTitle('Saved Routes', onBack: () => Navigator.of(context).maybePop()),
      if (_error != null)
        InlineState(kind: StateKind.error, title: 'Saved routes could not be loaded', message: _error!.message, actionLabel: 'Retry', onAction: _load)
      else if (routes == null)
        const InlineState(kind: StateKind.loading, title: 'Loading your saved routes…')
      else if (routes.isEmpty)
        const InlineState(icon: Icons.bookmark_border, title: 'No saved routes yet',
          message: 'Open a ride, go to its Route tab and tap Save route. Then use it when you plan the next ride.')
      else ...[
        Text('${routes.length} of $savedRouteLimit · Only you see these. Use one when you plan a ride.', style: context.type.muted),
        // Design page 44: the name in Barlow, its stops and distance, and a delete button. The drawing keeps the real
        // stops and the road's credit, so it stays full width under the name.
        for (final route in routes) OutlineCard(padding: const EdgeInsets.all(Space.md), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(route.name, style: AppText.section, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(savedRouteSummary(route), style: AppText.title.copyWith(color: context.colors.textMuted)),
                Text(switch (route.destination) {
                  RidePoint(name: final name?) => 'To $name · Saved ${shortDate(route.createdAt.toLocal())}',
                  null => 'No destination · Saved ${shortDate(route.createdAt.toLocal())}',
                  _ => 'Saved ${shortDate(route.createdAt.toLocal())}',
                }, style: context.type.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              ])),
              const SizedBox(width: Space.sm),
              IconButton(tooltip: 'Delete ${route.name}', onPressed: _deleting.contains(route.id) ? null : () => _delete(route),
                style: IconButton.styleFrom(backgroundColor: context.colors.surfaceMuted, minimumSize: const Size(44, 44)),
                icon: Icon(Icons.delete_outline, color: context.colors.dangerText)),
            ]),
            const SizedBox(height: Space.md),
            RoutePreview(plan: RoutePlan(revision: 0, destination: route.destination, breakpoints: route.breakpoints, road: route.road), height: 120),
          ])),
      ],
    ]));
  }
}
