import 'dart:math' as math;

import '../api/models.dart';
import '../widgets/common.dart' show directKm;

/// Within this distance a stop counts as reached, so the next one is shown instead.
const arrivalKm = 0.15;

/// The stop a rider at [here] is heading to, estimated from the closest straight leg of the route ([stops] are the
/// breakpoints in order, then the destination). There is no road routing, so this is a straight-line estimate.
({int index, double km})? nextStop(RidePoint here, List<RidePoint> stops) {
  if (stops.isEmpty) return null;
  var next = 0;
  if (stops.length > 1) {
    var best = double.infinity;
    for (var i = 0; i < stops.length - 1; i++) {
      final (distance, along) = _toLeg(here, stops[i], stops[i + 1]);
      if (distance < best) {
        best = distance;
        // Closest to the start of the leg: that stop is still ahead. Anywhere further along: the leg's end is next.
        next = along <= 0 ? i : i + 1;
      }
    }
  }
  var km = directKm(here.latitude, here.longitude, stops[next].latitude, stops[next].longitude);
  if (km <= arrivalKm && next < stops.length - 1) {
    next++;
    km = directKm(here.latitude, here.longitude, stops[next].latitude, stops[next].longitude);
  }
  return (index: next, km: km);
}

/// Distance in km from [p] to the segment [a]–[b], and where the closest point lies along it (0 = at [a], 1 = at [b]),
/// on a flat projection around [p] that is accurate enough at ride scale.
(double, double) _toLeg(RidePoint p, RidePoint a, RidePoint b) {
  const kmPerDegree = 111.32;
  final scale = math.cos(p.latitude * math.pi / 180);
  double x(RidePoint q) => (q.longitude - p.longitude) * kmPerDegree * scale;
  double y(RidePoint q) => (q.latitude - p.latitude) * kmPerDegree;
  final ax = x(a), ay = y(a), bx = x(b), by = y(b);
  final dx = bx - ax, dy = by - ay;
  final length2 = dx * dx + dy * dy;
  final t = length2 == 0 ? 0.0 : ((-ax) * dx + (-ay) * dy) / length2;
  final clamped = t.clamp(0.0, 1.0);
  final cx = ax + clamped * dx, cy = ay + clamped * dy;
  return (math.sqrt(cx * cx + cy * cy), clamped);
}

/// The name of stop [index] of [route], such as "Riverside Cafe", or "Breakpoint 2" or "Destination" when it has none.
/// A non-breaking space keeps the number with its word.
String stopName(RoutePlan route, int index) => route.stops[index].name ??
    (route.destination != null && index == route.stops.length - 1 ? 'Destination' : 'Breakpoint\u00A0${index + 1}');

/// "8 s ago", "2 min ago", "1 h ago": short relative times for live data.
String agoShort(DateTime time, [DateTime? now]) {
  final seconds = (now ?? DateTime.now()).difference(time).inSeconds;
  // Non-breaking spaces keep a number and its unit on one line.
  if (seconds < 5) return 'just now';
  if (seconds < 60) return '$seconds\u00A0s ago';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes\u00A0min ago';
  return '${minutes ~/ 60}\u00A0h ago';
}

/// "±12 m" for a reading's accuracy radius.
String accuracy(double metres) =>
    metres < 1000 ? '±${metres.round()}\u00A0m' : '±${(metres / 1000).toStringAsFixed(1)}\u00A0km';
