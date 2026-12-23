import 'package:material_ui/material_ui.dart';

import '../theme.dart';

enum StopKind { start, breakpoint, destination }

/// One stop on a [RouteLine]: its name and a short line under it ("Start · 7:00 AM", "Breakpoint 1", "Destination").
class RouteStopItem {
  const RouteStopItem({required this.name, required this.kind, this.detail, this.trailing});
  final String name;
  final StopKind kind;
  final String? detail;

  /// An action for this stop, such as a remove button. It keeps its own semantics.
  final Widget? trailing;
}

/// The route as a line (design pages 21 and 23): a start dot, hollow breakpoint dots and a destination flag, joined in
/// brand blue, with the stops' names beside them.
class RouteLine extends StatelessWidget {
  const RouteLine({super.key, required this.stops, this.dense = false});
  final List<RouteStopItem> stops;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < stops.length; i++) IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 20, child: Column(children: [
          SizedBox(height: 18, child: Center(child: _Marker(kind: stops[i].kind))),
          if (i < stops.length - 1) Expanded(child: Center(child: Container(width: 2, color: AppColors.brand))),
        ])),
        const SizedBox(width: Space.md),
        Expanded(child: Padding(padding: EdgeInsets.only(bottom: i < stops.length - 1 ? (dense ? Space.sm : Space.md) : 0),
          child: Semantics(container: true, label: '${stops[i].name}, ${stops[i].detail ?? _kindLabel(stops[i].kind)}', excludeSemantics: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(stops[i].name, style: AppText.title.copyWith(fontSize: 14), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (stops[i].detail != null) Text(stops[i].detail!, style: context.type.muted.copyWith(fontSize: 12)),
            ])))),
        if (stops[i].trailing != null) Padding(padding: EdgeInsets.only(bottom: i < stops.length - 1 ? Space.xs : 0),
          child: Align(alignment: Alignment.topCenter, child: stops[i].trailing)),
      ])),
    ]);
  }

  static String _kindLabel(StopKind kind) => switch (kind) {
    StopKind.start => 'Start',
    StopKind.breakpoint => 'Breakpoint',
    StopKind.destination => 'Destination',
  };
}

class _Marker extends StatelessWidget {
  const _Marker({required this.kind});
  final StopKind kind;

  @override
  Widget build(BuildContext context) => switch (kind) {
    StopKind.start => Container(width: 12, height: 12, decoration: const BoxDecoration(color: AppColors.brand, shape: BoxShape.circle)),
    StopKind.breakpoint => Container(width: 12, height: 12, decoration: BoxDecoration(color: context.colors.surface, shape: BoxShape.circle,
      border: Border.all(color: AppColors.brand, width: 2.5))),
    StopKind.destination => const Icon(Icons.flag_outlined, size: 18, color: AppColors.brand),
  };
}
