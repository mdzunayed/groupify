import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/models.dart';
import '../api/polyline.dart';
import '../api/road_router.dart';
import 'map_imagery.dart';
import 'route_editor.dart';

/// Routing a test puts in place of the build's own.
@visibleForTesting
RoadRouter? debugRoadRouter;

/// Routing with this build's map key (or a test's), or none when the build has no key. Pass it to [releaseRoadRouter]
/// when done.
RoadRouter? openRoadRouter() {
  final imagery = mapImagery;
  return debugRoadRouter ?? (imagery == null ? null : RoadRouter(imagery.key));
}

/// Closes a router from [openRoadRouter], unless it is a test's.
void releaseRoadRouter(RoadRouter router) {
  if (!identical(router, debugRoadRouter)) router.close();
}

enum RoadStatus {
  /// Fewer than two stops, or this build cannot ask for roads.
  none,

  /// Waiting for a pause in editing, or asking Geoapify for a leg.
  finding,

  /// Every leg has its road.
  ready,

  /// The road for at least one leg could not be found.
  failed,
}

/// Finds the road between a draft route's stops while the leader plans it (ADR-070). Once editing pauses it asks
/// Geoapify for each leg it does not have yet, one at a time, and keeps every leg it found for the session, so moving
/// back to an earlier plan asks for nothing. A route opened with a saved road route starts with its legs.
class RoadPlanner extends ChangeNotifier {
  RoadPlanner({required this.draft, required this._mode, RoadRoute? saved, RoadRouter? router,
    this.pause = const Duration(milliseconds: 600)})
      : _router = router ?? _buildRouter(), _ownsRouter = router == null {
    if (saved != null) _seed(saved);
    draft.addListener(_changed);
    _changed();
  }

  /// Routing with this build's map key, or none when the build has no key.
  static RoadRouter? _buildRouter() {
    final imagery = mapImagery;
    return debugRoadRouter ?? (imagery == null ? null : RoadRouter(imagery.key));
  }

  final RouteDraft draft;

  /// How long editing must pause before a leg is asked for.
  final Duration pause;

  final RoadRouter? _router;
  final bool _ownsRouter;
  RoadMode _mode;
  final _legs = <String, RoadLeg>{};
  final _failed = <String>{};
  RoadRoute? _saved;
  String? _savedId;
  (String, RoadRoute)? _fitted;
  Timer? _wait;
  Future<void>? _running;
  var _disposed = false;

  RoadMode get mode => _mode;
  set mode(RoadMode value) {
    if (value == _mode) return;
    _mode = value;
    _changed();
  }

  /// Whether this build can ask for roads at all.
  bool get canFind => _router != null;

  static String _key(RidePoint from, RidePoint to, RoadMode mode) =>
      '${mode.name} ${from.latitude},${from.longitude} ${to.latitude},${to.longitude}';

  List<String> get _keys {
    final stops = draft.stops;
    return [for (var i = 0; i + 1 < stops.length; i++) _key(stops[i], stops[i + 1], _mode)];
  }

  bool _missing(String key) => !_legs.containsKey(key) && !_failed.contains(key);

  void _seed(RoadRoute saved) {
    final stops = draft.stops;
    if (saved.legs.length != stops.length - 1) return;
    for (var i = 0; i < saved.legs.length; i++) {
      _legs[_key(stops[i], stops[i + 1], saved.mode)] = saved.legs[i];
    }
    _saved = saved;
    _savedId = [for (var i = 0; i + 1 < stops.length; i++) _key(stops[i], stops[i + 1], saved.mode)].join('|');
  }

  /// Takes the legs of [road], found earlier for the draft's current stops, as when a saved route is used, so nothing
  /// is asked again. A road found for the other vehicle's roads is not used: those legs are found for this one.
  void adopt(RoadRoute? road) {
    if (_disposed || road == null) return;
    _seed(road);
    _changed();
  }

  /// The road of each leg in order (from stop 1 to stop 2 first), or null for a leg whose road is not found yet.
  List<RoadLeg?> get legs => [for (final key in _keys) _legs[key]];

  RoadStatus get status {
    final keys = _keys;
    if (keys.isEmpty) return RoadStatus.none;
    if (keys.every(_legs.containsKey)) return RoadStatus.ready;
    if (_router == null) return RoadStatus.none;
    if (_running == null && _wait == null && keys.any(_failed.contains)) return RoadStatus.failed;
    return RoadStatus.finding;
  }

  /// The road route to save with the stops, or null until every leg has its road. Each leg's line is simplified just
  /// enough to keep to the server's limits. Unchanged stops give back the saved road route as it was.
  RoadRoute? get road {
    final keys = _keys;
    if (keys.isEmpty || !keys.every(_legs.containsKey)) return null;
    final id = keys.join('|');
    if (_saved != null && id == _savedId) return _saved;
    if (_fitted?.$1 != id) {
      final lines = fitRoadLines([for (final key in keys) _legs[key]!.points]);
      _fitted = (id, RoadRoute(mode: _mode, legs: [
        for (var i = 0; i < keys.length; i++) RoadLeg(distanceMeters: _legs[keys[i]]!.distanceMeters, points: lines[i]),
      ]));
    }
    return _fitted!.$2;
  }

  void _changed() {
    if (_disposed) return;
    _wait?.cancel();
    _wait = null;
    if (_router != null && _keys.any(_missing)) {
      _wait = Timer(pause, () {
        _wait = null;
        _find();
      });
    }
    notifyListeners();
  }

  Future<void> _find() => _running ??= _ask().whenComplete(() {
    _running = null;
    if (!_disposed) notifyListeners();
  });

  Future<void> _ask() async {
    // A newer edit (a pending pause) stops the run; the pause starts it again with the stops as they are then.
    while (!_disposed && _wait == null) {
      final keys = _keys, stops = draft.stops, mode = _mode;
      final index = keys.indexWhere(_missing);
      if (index < 0) return;
      try {
        _legs[keys[index]] = await _router!.leg(stops[index], stops[index + 1], mode);
      } on RoadRouteException {
        _failed.add(keys[index]);
      }
      if (!_disposed) notifyListeners();
    }
  }

  /// Asks for the missing legs now, without waiting for a pause, and completes once every leg is found or has failed.
  Future<void> settle() async {
    while (!_disposed && _router != null) {
      _wait?.cancel();
      _wait = null;
      if (!_keys.any(_missing) && _running == null) return;
      await _find();
    }
  }

  /// Asks again for the legs whose road could not be found.
  void retry() {
    if (_disposed || _router == null) return;
    _failed.clear();
    _wait?.cancel();
    _wait = null;
    _find();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _wait?.cancel();
    draft.removeListener(_changed);
    if (_ownsRouter) _router?.close();
    super.dispose();
  }
}
