import 'dart:math' as math;

import '../api/models.dart';
import '../widgets/common.dart' show directKm;

/// Within this distance a stop counts as reached, so the next one is shown instead.
const arrivalKm = 0.15;

/// The stop a rider at [here] is heading to, estimated from the closest straight leg of the route ([stops] are the
/// breakpoints in order, then the destination). This straight-line estimate is used when the route has no road, or the
/// rider cannot be placed on it ([alongRoad]).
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

/// A rider further than this from the planned road is measured in straight lines instead.
const offRoadKm = 0.25;

/// Where a rider is on the planned road: the stop they are heading to ([next] counts the breakpoints in order, then
/// the destination), and how far along the road that stop ([nextKm]) and the end of the route ([endKm]) are.
typedef RoadPosition = ({int next, double nextKm, double endKm});

/// Places on the road this much further from the rider than the closest one may be where the rider is, too.
const _nearKm = 0.03;

/// Places on the road this close to each other, along it, give the same distances near enough.
const _sameKm = 0.2;

/// A rider is taken to be on a pass of the road that runs within this many degrees of their direction.
const _headingDegrees = 60.0;

/// A rider has to move this far for their direction to count.
const _movedKm = 0.05;

/// Where a rider at [here] is on [route]'s road (ADR-071), measured along it from the point on it closest to them. Null
/// when the route has no road, the rider is more than [offRoadKm] from it, or the road passes them more than once and
/// [heading] (their direction, see [headingOf]) does not tell which pass they are on. The saved line is simplified, so
/// each leg's length along it is scaled to the road distance saved for the leg.
RoadPosition? alongRoad(RidePoint here, RoutePlan route, {double? heading}) {
  final road = route.road;
  final last = route.stops.length - 1;
  if (road == null || road.legs.length != last) return null;
  // The point of each segment of the road closest to the rider, in order along the road.
  final spots = <_Spot>[];
  var after = road.km;
  for (var leg = 0; leg < road.legs.length; leg++) {
    final points = road.legs[leg].points;
    final legKm = road.legs[leg].km;
    after -= legKm;
    final lengths = [
      for (var i = 1; i < points.length; i++)
        directKm(points[i - 1].latitude, points[i - 1].longitude, points[i].latitude, points[i].longitude),
    ];
    final line = lengths.fold(0.0, (total, length) => total + length);
    // A leg between two stops at the same place has no length to be on.
    if (line == 0) continue;
    var done = 0.0;
    for (var i = 0; i < lengths.length; i++) {
      if (lengths[i] > 0) {
        final (away, t) = _toLeg(here, points[i], points[i + 1]);
        final left = math.max(0.0, line - done - t * lengths[i]) / line * legKm;
        spots.add((leg: leg, away: away, left: left, end: after + left, from: points[i], to: points[i + 1]));
      }
      done += lengths[i];
    }
  }
  if (spots.isEmpty) return null;
  final closest = spots.map((spot) => spot.away).reduce(math.min);
  if (closest > offRoadKm) return null;

  // Each stretch of the road that stays near the rider is one pass, and its closest point is where they would be. The
  // road stays near from one segment to the next only if the point where they meet is near.
  final reach = closest + _nearKm;
  var passes = <_Spot>[];
  _Spot? pass;
  for (final spot in spots) {
    final near = spot.away <= reach;
    if (pass != null && (!near || directKm(here.latitude, here.longitude, spot.from.latitude, spot.from.longitude) > reach)) {
      passes.add(pass);
      pass = null;
    }
    if (near && (pass == null || spot.away < pass.away)) pass = spot;
  }
  if (pass != null) passes.add(pass);
  if (heading != null && passes.length > 1) {
    final ahead = [for (final p in passes) if (_turn(heading, bearing(p.from, p.to)) <= _headingDegrees) p];
    if (ahead.isNotEmpty) passes = ahead;
  }
  final ends = passes.map((p) => p.end);
  if (ends.reduce(math.max) - ends.reduce(math.min) > _sameKm) return null;
  final at = passes.reduce((a, b) => b.away < a.away ? b : a);

  var next = at.leg + 1;
  var nextKm = at.left;
  while (nextKm <= arrivalKm && next < last) {
    nextKm += road.legs[next].km;
    next++;
  }
  return (next: next, nextKm: nextKm, endKm: at.end);
}

/// The point of a segment of the road closest to the rider: its leg, how far it is from the rider, how far the road
/// runs from it to the end of the leg ([left]) and to the end of the route ([end]), and the segment itself.
typedef _Spot = ({int leg, double away, double left, double end, RidePoint from, RidePoint to});

/// The direction a rider at [here] last moved in, in degrees clockwise from north: from the latest point of their
/// [trail] at least 50 m away, or null when there is none.
double? headingOf(RidePoint here, List<RidePoint> trail) {
  for (var i = trail.length - 1; i >= 0; i--) {
    final from = trail[i];
    if (directKm(from.latitude, from.longitude, here.latitude, here.longitude) >= _movedKm) return bearing(from, here);
  }
  return null;
}

/// The direction from [from] to [to], in degrees clockwise from north.
double bearing(RidePoint from, RidePoint to) {
  double rad(double d) => d * math.pi / 180;
  final f1 = rad(from.latitude), f2 = rad(to.latitude), dl = rad(to.longitude - from.longitude);
  final y = math.sin(dl) * math.cos(f2);
  final x = math.cos(f1) * math.sin(f2) - math.sin(f1) * math.cos(f2) * math.cos(dl);
  return (math.atan2(y, x) * 180 / math.pi) % 360;
}

/// How far apart two directions are, from 0 to 180 degrees.
double _turn(double a, double b) {
  final d = (a - b) % 360;
  return d > 180 ? 360 - d : d;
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
