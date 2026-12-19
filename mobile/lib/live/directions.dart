import 'dart:math' as math;

import '../api/models.dart';
import 'navigation.dart';

/// An instruction on the planned road: where it is, measured along the road from the start of the route, and what to do
/// there.
typedef Maneuver = ({double atKm, String text, String? type});

/// The rider's next instruction and how far along the road it is.
typedef NextManeuver = ({Maneuver maneuver, double inKm});

/// Turn-by-turn directions and the time left along a route's planned road (OD-05, ADR-086), from Geoapify's directions
/// for each leg. Positions come from [alongRoad], which measures along the saved road, so each leg's steps are scaled to
/// the saved leg's length; Geoapify's road and the saved one are the same road between the same stops.
class RouteDirections {
  RouteDirections._(this.maneuvers, this._km, this._seconds);

  /// Directions for [route] from [legs], one for each of its road legs in order. Null when they do not fit the route.
  /// Each leg's last instruction becomes "Arrive at" the stop it ends at, so a breakpoint is not called the destination.
  static RouteDirections? build(RoutePlan route, List<LegDirections> legs) {
    final road = route.road;
    if (road == null || legs.length != road.legs.length) return null;
    final maneuvers = <Maneuver>[];
    // Distance and time from the start of the route at the end of each step: the time along the road, piece by piece.
    final km = <double>[0], seconds = <double>[0];
    var legStartKm = 0.0, legStartSeconds = 0.0;
    for (var i = 0; i < legs.length; i++) {
      final saved = road.legs[i].km, leg = legs[i];
      final total = leg.steps.fold(0.0, (sum, step) => sum + step.distanceMeters) / 1000;
      final scale = total > 0 ? saved / total : 0.0;
      var along = 0.0, time = 0.0;
      for (var s = 0; s < leg.steps.length; s++) {
        final step = leg.steps[s];
        final last = s == leg.steps.length - 1;
        maneuvers.add((atKm: legStartKm + along * scale,
          text: last ? 'Arrive at ${stopName(route, i + 1)}' : step.text, type: last ? 'Arrive' : step.type));
        along += step.distanceMeters / 1000;
        time += step.seconds;
        km.add(legStartKm + along * scale);
        seconds.add(legStartSeconds + time);
      }
      if (leg.steps.isEmpty && saved > 0) return null;
      legStartKm += saved;
      legStartSeconds += leg.steps.isEmpty ? 0 : time;
    }
    return RouteDirections._(maneuvers, km, seconds);
  }

  final List<Maneuver> maneuvers;
  final List<double> _km;
  final List<double> _seconds;

  /// Geoapify's travel time for the whole route, in seconds.
  double get totalSeconds => _seconds.last;

  /// Geoapify's travel time from [positionKm] along the road to the end of the route, in seconds.
  double secondsLeft(double positionKm) => math.max(0, totalSeconds - _secondsAt(positionKm));

  double _secondsAt(double positionKm) {
    if (positionKm <= _km.first) return 0;
    for (var i = 1; i < _km.length; i++) {
      if (positionKm <= _km[i]) {
        final span = _km[i] - _km[i - 1];
        final t = span <= 0 ? 1.0 : (positionKm - _km[i - 1]) / span;
        return _seconds[i - 1] + t * (_seconds[i] - _seconds[i - 1]);
      }
    }
    return totalSeconds;
  }

  /// The first instruction further along the road than [positionKm], or null past the last one. An instruction within
  /// 20 m behind the rider still counts as ahead, since positions on the road are a little uncertain.
  NextManeuver? next(double positionKm) {
    for (final maneuver in maneuvers) {
      if (maneuver.atKm > positionKm - 0.02) {
        return (maneuver: maneuver, inKm: math.max(0, maneuver.atKm - positionKm));
      }
    }
    return null;
  }
}

/// "25 min", "1 h 5 min": a travel time rounded up to the minute. Non-breaking spaces keep each number with its unit.
String travelTime(double seconds) {
  final minutes = math.max(1, (seconds / 60).ceil());
  if (minutes < 60) return '$minutes\u00A0min';
  final rest = minutes % 60;
  return rest == 0 ? '${minutes ~/ 60}\u00A0h' : '${minutes ~/ 60}\u00A0h $rest\u00A0min';
}
