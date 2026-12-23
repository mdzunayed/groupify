import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'motion.dart';

/// Draws the saved stops on a plain coordinate canvas: numbered breakpoints in order and the destination, joined by the
/// saved road route when there is one and by dotted straight lines otherwise. It loads no map tiles.
class RoutePreview extends StatelessWidget {
  const RoutePreview({super.key, required this.plan, this.height = 260, this.drawIn = false});
  final RoutePlan plan;
  final double height;

  /// Whether the lines draw themselves (page 76) when they first show and again when a stop or the road changes, as
  /// they do while planning. A saved route in a list is drawn at once.
  final bool drawIn;

  @override
  Widget build(BuildContext context) {
    final stops = plan.stops.length;
    return Semantics(
      label: plan.isEmpty ? 'No route saved' : 'Route preview with ${plan.breakpoints.length} breakpoints'
          '${plan.destination == null ? '' : ' and a destination'}${plan.road == null ? '' : ', joined by the road'}',
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(borderRadius: BorderRadius.circular(Radii.xl), child: Container(
          height: height,
          decoration: BoxDecoration(color: context.colors.surfaceMuted, border: Border.all(color: context.colors.border), borderRadius: BorderRadius.circular(Radii.xl)),
          child: stops == 0
              ? Center(child: Text('No route saved yet', style: context.type.muted))
              : !drawIn ? CustomPaint(painter: _RoutePainter(plan, context.colors))
              : PlayOnce(trigger: routeDrawKey(plan.stops, plan.road?.legs ?? const []), duration: Motion.routeDraw,
                  curve: Curves.easeInOutCubic, builder: (context, t) => CustomPaint(painter: _RoutePainter(plan, context.colors, t))),
        )),
        // The road comes from Geoapify, built on OpenStreetMap data, whose terms ask for this credit. It sits under the
        // drawing, so it never hides a stop and is never cut off.
        if (stops > 0 && plan.road != null) Padding(padding: const EdgeInsets.only(top: Space.xs, left: Space.xs),
          child: Text('Road by Geoapify · © OpenStreetMap contributors', style: context.type.caption)),
      ]),
    );
  }
}

/// What makes a planned route draw itself again: a stop that moved, or a road that came back different.
Object routeDrawKey(List<RidePoint> stops, List<RoadLeg?> legs) => Object.hashAll([
  for (final stop in stops) ...[stop.latitude, stop.longitude],
  for (final leg in legs) leg == null ? null : Object.hash(leg.distanceMeters, leg.points.length),
]);

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.plan, this.colors, [this.progress = 1]);
  final RoutePlan plan;
  final GColors colors;

  /// How much of the lines is drawn, from 0 to 1; the stops always show.
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = colors.border.withValues(alpha: 0.7)..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final points = plan.stops;
    final road = plan.road;
    // The view fits the stops and the road between them.
    final shown = [...points, for (final leg in road?.legs ?? const <RoadLeg>[]) ...leg.points];
    final meanLat = shown.map((p) => p.latitude).reduce((a, b) => a + b) / shown.length;
    final scaleX = math.cos(meanLat * math.pi / 180);
    final xs = shown.map((p) => p.longitude * scaleX).toList(), ys = shown.map((p) => p.latitude).toList();
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max), minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    const pad = 40.0;
    final spanX = math.max(maxX - minX, 1e-9), spanY = math.max(maxY - minY, 1e-9);
    final scale = math.min((size.width - pad * 2) / spanX, (size.height - pad * 2) / spanY);
    final offsetX = (size.width - spanX * scale) / 2, offsetY = (size.height - spanY * scale) / 2;
    Offset at(RidePoint p) => shown.length == 1
        ? size.center(Offset.zero)
        : Offset(offsetX + (p.longitude * scaleX - minX) * scale, size.height - (offsetY + (p.latitude - minY) * scale));

    final line = Paint()..color = AppColors.brand..strokeWidth = 3..strokeCap = StrokeCap.round;
    final roadLine = Paint()..color = AppColors.brand..strokeWidth = 4..style = PaintingStyle.stroke..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final lines = [
      for (var i = 0; i + 1 < points.length; i++) road != null ? road.legs[i].points.map(at).toList() : [at(points[i]), at(points[i + 1])],
    ];
    for (final leg in drawnPart(lines, progress, distance: (a, b) => (b - a).distance, lerp: (a, b, f) => Offset.lerp(a, b, f)!)) {
      if (leg.length < 2) continue;
      if (road != null) {
        final path = Path()..moveTo(leg.first.dx, leg.first.dy);
        for (final point in leg.skip(1)) {
          path.lineTo(point.dx, point.dy);
        }
        canvas.drawPath(path, roadLine);
        continue;
      }
      final a = leg.first, b = leg.last;
      final length = (b - a).distance;
      final direction = (b - a) / math.max(length, 1);
      for (double d = 0; d < length; d += 12) {
        canvas.drawLine(a + direction * d, a + direction * math.min(d + 6, length), line);
      }
    }

    for (var i = 0; i < points.length; i++) {
      final isDestination = plan.destination != null && i == points.length - 1;
      final center = at(points[i]);
      canvas.drawCircle(center, 16, Paint()..color = Colors.white);
      canvas.drawCircle(center, 13, Paint()..color = isDestination ? AppColors.night : AppColors.brand);
      if (isDestination) {
        // A small flag: pole plus pennant.
        final white = Paint()..color = Colors.white;
        canvas.drawRect(Rect.fromLTWH(center.dx - 4, center.dy - 7, 2, 14), white);
        canvas.drawPath(Path()
          ..moveTo(center.dx - 2, center.dy - 7)
          ..lineTo(center.dx + 6, center.dy - 3.5)
          ..lineTo(center.dx - 2, center.dy)
          ..close(), white);
      } else {
        final painter = TextPainter(
          text: TextSpan(text: '${i + 1}', style: const TextStyle(fontFamily: 'Montserrat', fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(_RoutePainter oldDelegate) => oldDelegate.plan != plan || oldDelegate.colors != colors ||
      oldDelegate.progress != progress;
}
