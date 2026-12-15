import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/route_editor.dart';

/// Lets a Leader or Co-leader change a planned ride's route. Pops with the saved plan.
class RouteEditScreen extends StatefulWidget {
  const RouteEditScreen({super.key, required this.community, required this.rideId, required this.plan});
  final Community community;
  final String rideId;
  final RoutePlan plan;

  @override
  State<RouteEditScreen> createState() => _RouteEditScreenState();
}

class _RouteEditScreenState extends State<RouteEditScreen> {
  late final _draft = RouteDraft.from(widget.plan);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _error = null; });
    try {
      final saved = await AuthScope.read(context).api.saveRoute(widget.community.id, widget.rideId,
        expectedRevision: widget.plan.revision, destination: _draft.destination, breakpoints: _draft.breakpoints);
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
            RoutePlanner(draft: _draft, enabled: !_busy),
          ],
        ))),
      ]),
      bottomNavigationBar: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
        child: Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: Space.sm), child: Semantics(liveRegion: true,
              child: Text(_error!, style: AppText.muted.copyWith(color: AppColors.dangerText)))),
            ListenableBuilder(listenable: _draft, builder: (context, _) => FilledButton(
              onPressed: _busy || _draft.sameAs(widget.plan) ? null : _save,
              child: Text(_busy ? 'Saving…' : 'Save Route'))),
          ],
        ))),
      )),
    );
  }
}
