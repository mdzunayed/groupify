import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import 'ride_signals.dart';

/// How old a rider's last point may be and still be called live. A rider standing still sends nothing new, so an
/// older point means "last seen", not "gone".
const liveWindow = Duration(minutes: 2);

/// Other riders' recent positions on an active ride. They are loaded only after the rider chooses to see them, and
/// only while the live screen is in the foreground. A failed refresh clears what was shown, so nothing stale passes
/// for current.
class RiderPositions extends ChangeNotifier {
  RiderPositions({required this.api, required this.communityId, required this.rideId,
    this.interval = const Duration(seconds: 15), this.signals, DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _hints = signals?.topics(communityId, rideId).listen((topics) {
      if (topics.contains(RideTopic.locations) || topics.contains(RideTopic.ride)) unawaited(refresh());
    });
  }

  final ApiClient api;
  final String communityId;
  final String rideId;
  final Duration interval;

  /// Ride change hints. While they arrive, positions refresh on each hint and poll only every [hintedInterval].
  final RideSignalFeed? signals;
  static const hintedInterval = Duration(seconds: 60);
  StreamSubscription<Set<RideTopic>>? _hints;
  final DateTime Function() _clock;

  bool visible = false;
  bool loading = false;
  List<RiderLocation> locations = const [];
  DateTime? refreshedAt;
  ApiException? error;

  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> show() async {
    if (visible) return;
    visible = true;
    _notify();
    await refresh();
  }

  /// Stops loading and forgets every position that was shown.
  void hide() {
    visible = false;
    _generation++;
    _timer?.cancel();
    _timer = null;
    locations = const [];
    refreshedAt = null;
    error = null;
    loading = false;
    _notify();
  }

  Future<void> refresh() async {
    if (!visible || _disposed) return;
    _timer?.cancel();
    _timer = null;
    final generation = ++_generation;
    loading = true;
    _notify();
    ApiException? failure;
    List<RiderLocation> result = const [];
    try {
      result = await api.riderLocations(communityId, rideId);
    } on ApiException catch (caught) {
      failure = caught;
    }
    if (_disposed || generation != _generation) return;
    loading = false;
    error = failure;
    locations = failure == null ? List.unmodifiable(result) : const [];
    refreshedAt = failure == null ? _clock() : null;
    // Temporary failures keep polling; a ride that ended or a rider who left needs a decision on the screen.
    if (failure == null || _temporary(failure)) _timer = Timer(signals?.isLive(rideId) == true ? hintedInterval : interval, refresh);
    _notify();
  }

  static bool _temporary(ApiException error) =>
      error.kind == ApiFailure.network || error.kind == ApiFailure.unavailable || error.kind == ApiFailure.rateLimited;

  /// Positions of everyone except [accountId] (normally the signed-in rider, whose own reading is shown separately).
  List<RiderLocation> others(String? accountId) => [for (final l in locations) if (l.accountId != accountId) l];

  bool isLive(RiderLocation location) => _clock().difference(location.capturedAt) <= liveWindow;

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_hints?.cancel());
    super.dispose();
  }
}
