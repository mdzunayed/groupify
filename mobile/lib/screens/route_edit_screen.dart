import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/road_planner.dart';
import '../widgets/route_editor.dart';

/// Lets a Leader or Co-leader change a planned ride's route. Pops with the saved plan.
class RouteEditScreen extends StatefulWidget {
  const RouteEditScreen({super.key, required this.community, required this.rideId, required this.plan, this.vehicle});
  final Community community;
  final String rideId;
  final RoutePlan plan;

  /// The ride's type, which decides the roads the route follows.
  final RiderType? vehicle;

  @override
  State<RouteEditScreen> createState() => _RouteEditScreenState();
}

class _RouteEditScreenState extends State<RouteEditScreen> {
  late final _draft = RouteDraft.from(widget.plan);
  late final _road = RoadPlanner(draft: _draft, mode: RoadMode.of(widget.vehicle), saved: widget.plan.road);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _road.dispose();
    _draft.dispose();
    super.dispose();
  }

  /// Whether saving would change anything: the stops, or a road found for stops saved without one.
  bool get _changed => !_draft.sameAs(widget.plan) || !(_road.road?.sameAs(widget.plan.road) ?? widget.plan.road == null);

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final api = AuthScope.read(context).api;
    setState(() { _busy = true; _error = null; });
    // The road is saved with the stops when it is found in time; without it, riders see straight lines between stops.
    await _road.settle().timeout(const Duration(seconds: 30), onTimeout: () {});
    if (!mounted) return;
    try {
      final saved = await api.saveRoute(widget.community.id, widget.rideId,
        expectedRevision: widget.plan.revision, destination: _draft.destination, breakpoints: _draft.breakpoints, road: _road.road);
      navigator.pop(saved);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.kind == ApiFailure.conflict
            ? 'The route or the ride changed since you opened it, or the ride has started. Go back to see the latest route.'
            : error.message;
      });
    }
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
              Expanded(child: Semantics(header: true, child: Text('Edit Route', style: AppText.display.copyWith(fontSize: 30)))),
            ]),
            const SizedBox(height: Space.xl),
            RoutePlanner(draft: _draft, road: _road, enabled: !_busy, offerSavedRoutes: true),
          ],
        ))),
      ]),
      bottomNavigationBar: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
        child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: Semantics(liveRegion: true,
              child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
            ListenableBuilder(listenable: Listenable.merge([_draft, _road]), builder: (context, _) => FilledButton(
              onPressed: _busy || !_changed ? null : _save,
              child: Text(_busy ? 'Saving…' : 'Save Route'))),
          ],
        ))),
      )),
    );
  }
}
