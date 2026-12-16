import 'dart:math' as math;

import 'models.dart';

// Road routes are saved as encoded polylines with six decimal places, latitude first (ADR-070). The codec uses plain
// arithmetic rather than bit shifts, so values stay exact on the web, where bit operations work on 32 bits.

/// [points] as an encoded polyline with six decimal places.
String encodePolyline(List<RidePoint> points) {
  final text = StringBuffer();
  var lastLatitude = 0, lastLongitude = 0;
  void write(int delta) {
    var rest = delta < 0 ? -2 * delta - 1 : 2 * delta;
    while (rest >= 32) {
      text.writeCharCode(32 + rest % 32 + 63);
      rest ~/= 32;
    }
    text.writeCharCode(rest + 63);
  }
  for (final point in points) {
    final latitude = (point.latitude * 1e6).round(), longitude = (point.longitude * 1e6).round();
    write(latitude - lastLatitude);
    write(longitude - lastLongitude);
    lastLatitude = latitude;
    lastLongitude = longitude;
  }
  return text.toString();
}

/// The points of an encoded polyline with six decimal places. Throws [FormatException] when [text] is malformed or a
/// point leaves WGS84, as the server refuses it then too.
List<RidePoint> decodePolyline(String text) {
  var index = 0, latitude = 0, longitude = 0;
  int delta() {
    var value = 0, factor = 1;
    for (var shift = 0; ; shift += 5) {
      if (index >= text.length || shift > 30) throw const FormatException('Polyline ends early');
      final chunk = text.codeUnitAt(index++) - 63;
      if (chunk < 0 || chunk > 63) throw const FormatException('Polyline has a character outside ? to ~');
      value += chunk % 32 * factor;
      factor *= 32;
      if (chunk < 32) return value.isOdd ? -(value + 1) ~/ 2 : value ~/ 2;
    }
  }
  final points = <RidePoint>[];
  while (index < text.length) {
    latitude += delta();
    longitude += delta();
    if (latitude.abs() > 90000000 || longitude.abs() > 180000000) throw const FormatException('Polyline leaves WGS84');
    points.add(RidePoint(latitude / 1e6, longitude / 1e6));
  }
  return points;
}

/// The points of [line] that keep its shape to within [toleranceMeters] (Douglas–Peucker, on a flat projection that is
/// accurate enough at ride scale). The first and last points always stay.
List<RidePoint> simplifyLine(List<RidePoint> line, double toleranceMeters) {
  if (line.length <= 2) return List.of(line);
  const metresPerDegree = 111320.0;
  final scale = math.cos(line.first.latitude * math.pi / 180);
  final xs = [for (final p in line) p.longitude * metresPerDegree * scale];
  final ys = [for (final p in line) p.latitude * metresPerDegree];
  final keep = List<bool>.filled(line.length, false);
  keep[0] = true;
  keep[line.length - 1] = true;
  final tolerance = toleranceMeters * toleranceMeters;
  final spans = <(int, int)>[(0, line.length - 1)];
  while (spans.isNotEmpty) {
    final (first, last) = spans.removeLast();
    final ax = xs[first], ay = ys[first], dx = xs[last] - ax, dy = ys[last] - ay;
    final length = dx * dx + dy * dy;
    var farthest = -1;
    var most = tolerance;
    for (var i = first + 1; i < last; i++) {
      final px = xs[i] - ax, py = ys[i] - ay;
      final t = length == 0 ? 0.0 : ((px * dx + py * dy) / length).clamp(0.0, 1.0);
      final ex = px - t * dx, ey = py - t * dy;
      final distance = ex * ex + ey * ey;
      if (distance > most) {
        most = distance;
        farthest = i;
      }
    }
    if (farthest >= 0) {
      keep[farthest] = true;
      spans
        ..add((first, farthest))
        ..add((farthest, last));
    }
  }
  return [for (var i = 0; i < line.length; i++) if (keep[i]) line[i]];
}

/// The most points and characters a saved road route may have, as the server checks (ADR-070).
const roadPointLimit = 5000;
const roadCharacterLimit = 60000;

/// Each leg's line simplified just enough for the whole road route to keep to the server's limits: as close to the road
/// as two metres when it fits, and only the ends of each leg as a last resort.
List<List<RidePoint>> fitRoadLines(List<List<RidePoint>> lines) {
  for (final tolerance in const [2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0]) {
    final simplified = [for (final line in lines) simplifyLine(line, tolerance)];
    final points = simplified.fold(0, (total, line) => total + line.length);
    final characters = simplified.fold(0, (total, line) => total + encodePolyline(line).length);
    if (points <= roadPointLimit && characters <= roadCharacterLimit) return simplified;
  }
  return [for (final line in lines) [line.first, line.last]];
}
