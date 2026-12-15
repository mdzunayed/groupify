import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';

/// Draws the saved stops on a plain coordinate canvas: numbered breakpoints in order and the destination,
/// joined by dotted straight lines. It loads no map tiles (no provider is approved yet) and shows no road geometry.
class RoutePreview extends StatelessWidget {
  const RoutePreview({super.key, required this.plan, this.height = 260});
  final RoutePlan plan;
  final double height;

  @override
  Widget build(BuildContext context) {
    final stops = plan.stops.length;
    return Semantics(
      label: plan.isEmpty ? 'No route saved' : 'Route preview with ${plan.breakpoints.length} breakpoints${plan.destination == null ? '' : ' and a destination'}',
      child: ClipRRect(borderRadius: BorderRadius.circular(Radii.xl), child: Container(
        height: height,
        decoration: BoxDecoration(color: AppColors.canvas, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(Radii.xl)),
        child: stops == 0
            ? const Center(child: Text('No route saved yet', style: AppText.muted))
            : CustomPaint(painter: _RoutePainter(plan), size: Size.infinite),
      )),
    );
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.plan);
  final RoutePlan plan;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = AppColors.border.withValues(alpha: 0.7)..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final points = plan.stops;
    final meanLat = points.map((p) => p.latitude).reduce((a, b) => a + b) / points.length;
    final scaleX = math.cos(meanLat * math.pi / 180);
    final xs = points.map((p) => p.longitude * scaleX).toList(), ys = points.map((p) => p.latitude).toList();
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max), minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    const pad = 40.0;
    final spanX = math.max(maxX - minX, 1e-9), spanY = math.max(maxY - minY, 1e-9);
    final scale = math.min((size.width - pad * 2) / spanX, (size.height - pad * 2) / spanY);
    final offsetX = (size.width - spanX * scale) / 2, offsetY = (size.height - spanY * scale) / 2;
    Offset at(int i) => points.length == 1
        ? size.center(Offset.zero)
        : Offset(offsetX + (xs[i] - minX) * scale, size.height - (offsetY + (ys[i] - minY) * scale));

    final line = Paint()..color = AppColors.brand..strokeWidth = 3..strokeCap = StrokeCap.round;
    for (var i = 0; i + 1 < points.length; i++) {
      final a = at(i), b = at(i + 1);
      final length = (b - a).distance;
      final direction = (b - a) / math.max(length, 1);
      for (double d = 0; d < length; d += 12) {
        canvas.drawLine(a + direction * d, a + direction * math.min(d + 6, length), line);
      }
    }

    for (var i = 0; i < points.length; i++) {
      final isDestination = plan.destination != null && i == points.length - 1;
      final center = at(i);
      canvas.drawCircle(center, 16, Paint()..color = Colors.white);
      canvas.drawCircle(center, 13, Paint()..color = isDestination ? AppColors.text : AppColors.brand);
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
  bool shouldRepaint(_RoutePainter oldDelegate) => oldDelegate.plan != plan;
}
