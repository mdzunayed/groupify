import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../widgets/common.dart' show directKm;

/// One reading from the device.
class Fix {
  const Fix({required this.latitude, required this.longitude, required this.accuracyM, required this.capturedAt});
  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime capturedAt;
}

enum PermissionResult { granted, denied, deniedForever, serviceOff, unavailable }

/// Where fixes come from; the device by default, a fake in tests.
abstract class PositionSource {
  Future<PermissionResult> requestPermission();

  /// Readings as the rider moves.
  Stream<Fix> watch();

  /// One fresh reading now, for a rider who is standing still and so gets no new readings from [watch].
  Future<Fix> current();
}

/// Foreground-only device location at high accuracy, asking for a new reading about every 10 s or 10 m.
class DevicePositionSource implements PositionSource {
  const DevicePositionSource();

  @override
  Future<PermissionResult> requestPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return PermissionResult.serviceOff;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    return switch (permission) {
      LocationPermission.whileInUse || LocationPermission.always => PermissionResult.granted,
      LocationPermission.deniedForever => PermissionResult.deniedForever,
      _ => PermissionResult.denied,
    };
  }

  @override
  Stream<Fix> watch() {
    final settings = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(accuracy: LocationAccuracy.high, distanceFilter: 10, intervalDuration: const Duration(seconds: 10))
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10);
    // A reading can be briefly unavailable (indoors, a tunnel, a browser between readings); the watch carries on, so
    // only a withdrawn permission or switched-off location ends it.
    return Geolocator.getPositionStream(locationSettings: settings)
        .handleError((Object _) {}, test: (error) => error is! PermissionDeniedException && error is! LocationServiceDisabledException)
        .map(_fix);
  }

  @override
  Future<Fix> current() async => _fix(await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20))));

  static Fix _fix(Position p) => Fix(latitude: p.latitude, longitude: p.longitude, accuracyM: p.accuracy, capturedAt: p.timestamp);
}

enum SharingPhase {
  /// Not sharing.
  off,
  /// Asking the OS for permission and the server for consent.
  starting,
  /// Permission was refused, so nothing was sent and consent was not granted.
  denied,
  /// Consent granted, no usable reading yet.
  waitingForFix,
  /// At least one point reached the server.
  sharing,
  /// Collection stopped after a failure.
  failed,
  /// Stopping and revoking consent.
  stopping,
  /// Stopped on the phone, but the server did not confirm the revocation.
  revokeUncertain,
}

/// Shares this rider's position on one active ride while the live screen is open: explicit start, OS permission,
/// separate ride consent, then one point at a time. A failed upload stops collection rather than pretending to sync.
class LocationSharing extends ChangeNotifier {
  LocationSharing({required this.api, required this.communityId, required this.rideId,
    this.source = const DevicePositionSource(), DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ApiClient api;
  final String communityId;
  final String rideId;
  final PositionSource source;
  final DateTime Function() _clock;

  /// Readings this coarse are not sent (the API accepts up to 10 km, which says nothing useful about a rider).
  static const maxAccuracyM = 1000.0;

  /// Readings from just after the grant are skipped, so a phone clock a little behind the server's is not rejected.
  /// A fresh reading is asked for once the margin has passed.
  static const grantMargin = Duration(seconds: 2);

  /// A rider standing still gets no new readings, so after this long without one a fresh reading is asked for. It
  /// keeps a waiting rider's position current for the group.
  static const quietAfter = Duration(seconds: 60);

  SharingPhase phase = SharingPhase.off;
  String? problem;
  /// The latest usable reading from this phone, sent or not.
  Fix? lastFix;

  /// The latest reading the server stored, and when it stored it.
  Fix? lastSent;
  DateTime? lastReceivedAt;

  /// Straight-line distance between this phone's sent points while sharing on this screen.
  double coveredKm = 0;

  /// The points the server stored, one list per sharing session on this screen, for drawing the rider's own trail.
  final List<List<RidePoint>> trails = [];
  static const _trailLimit = 5000;
  int _trailPoints = 0;

  StreamSubscription<Fix>? _subscription;
  Timer? _quiet;
  Timer? _afterMargin;
  bool _marginRetried = false;
  bool _reading = false;
  DateTime? _lastReading;
  DateTime? _grantedAt;
  Fix? _anchor;
  Fix? _queued;
  bool _uploading = false;
  bool _disposed = false;

  bool get active => phase == SharingPhase.starting || phase == SharingPhase.waitingForFix || phase == SharingPhase.sharing;

  void _set(SharingPhase next, [String? message]) {
    phase = next;
    problem = message;
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (active || phase == SharingPhase.stopping) return;
    _set(SharingPhase.starting);
    PermissionResult permission;
    try {
      permission = await source.requestPermission();
    } catch (_) {
      permission = PermissionResult.unavailable;
    }
    if (_disposed || phase != SharingPhase.starting) return;
    if (permission != PermissionResult.granted) {
      _set(SharingPhase.denied, switch (permission) {
        PermissionResult.serviceOff => 'Location is turned off on this device. Turn it on, then try again.',
        PermissionResult.unavailable => 'This device cannot give Groupify its location, so nothing was shared.',
        PermissionResult.deniedForever => 'Location permission is blocked for Groupify. Allow it in the system settings, then try again.',
        _ => 'Location permission was not given, so nothing was shared.',
      });
      return;
    }
    try {
      await api.setLocationConsent(communityId, rideId, true);
    } on ApiException catch (error) {
      // The grant may have reached the server before the failure; taking it back is always allowed.
      unawaited(_revoke());
      if (!_disposed && phase == SharingPhase.starting) _set(SharingPhase.failed, 'Sharing could not start. ${error.message}');
      return;
    }
    if (_disposed || phase != SharingPhase.starting) {
      // Stopped while consent was being granted: take it back.
      unawaited(_revoke());
      return;
    }
    _grantedAt = _clock();
    _marginRetried = false;
    _anchor = null;
    lastFix = null;
    lastSent = null;
    lastReceivedAt = null;
    if (trails.isEmpty || trails.last.isNotEmpty) trails.add([]);
    _set(SharingPhase.waitingForFix);
    _lastReading = _clock();
    _subscription = source.watch().listen(_onFix, onError: (_) {
      unawaited(_stopWith(SharingPhase.failed, 'Location permission was withdrawn or location was turned off, so sharing stopped.'));
    });
    _quiet = Timer.periodic(const Duration(seconds: 15), (_) {
      if (active && _clock().difference(_lastReading!) >= quietAfter) unawaited(_readNow());
    });
  }

  /// Asks the device for one fresh reading.
  Future<void> _readNow() async {
    if (_reading || !active || _disposed) return;
    _reading = true;
    try {
      final fix = await source.current();
      if (active && !_disposed) _onFix(fix);
    } catch (_) {
      // No reading now; the stream, or the next quiet check, may still give one.
    } finally {
      _reading = false;
    }
  }

  void _cancelTimers() {
    _quiet?.cancel();
    _quiet = null;
    _afterMargin?.cancel();
    _afterMargin = null;
  }

  void _onFix(Fix fix) {
    if (!active) return;
    final now = _clock();
    _lastReading = now;
    if (fix.accuracyM.isNaN || fix.accuracyM < 0 || fix.accuracyM > maxAccuracyM) return;
    // The server only takes points captured after its consent grant and not in the future. The grant time is read on
    // this phone after the server answered, plus a margin for a phone clock that runs slightly behind the server's.
    final earliest = _grantedAt!.add(grantMargin);
    if (fix.capturedAt.isBefore(earliest)) {
      // Often the first reading is taken within the margin, and a rider standing still would get no other, so a fresh
      // one is asked for once the margin has passed. An older, cached reading is only skipped: asking again could
      // return the same reading over and over.
      final recent = !fix.capturedAt.isBefore(_grantedAt!.subtract(const Duration(seconds: 30)));
      if (recent && !_marginRetried) {
        _marginRetried = true;
        final wait = earliest.difference(now) + const Duration(milliseconds: 250);
        _afterMargin = Timer(wait.isNegative ? Duration.zero : wait, () {
          _afterMargin = null;
          unawaited(_readNow());
        });
      }
      return;
    }
    final captured = fix.capturedAt.isAfter(now) ? now : fix.capturedAt;
    final reading = Fix(latitude: fix.latitude, longitude: fix.longitude, accuracyM: fix.accuracyM, capturedAt: captured);
    lastFix = reading;
    if (!_disposed) notifyListeners();
    if (_uploading) {
      _queued = reading;
    } else {
      unawaited(_upload(reading));
    }
  }

  Future<void> _upload(Fix fix) async {
    _uploading = true;
    try {
      double round(double v, int places) => double.parse(v.toStringAsFixed(places));
      final receivedAt = await api.uploadLocation(communityId, rideId, sampleId: newRequestKey(), capturedAt: fix.capturedAt,
        latitude: round(fix.latitude, 6), longitude: round(fix.longitude, 6), accuracyM: round(fix.accuracyM, 2));
      lastReceivedAt = receivedAt;
      lastSent = fix;
      _addToTrail(fix);
    } on ApiException catch (error) {
      _uploading = false;
      _queued = null;
      // A stop or a closed screen already ended collection; a late failure must not restart the revocation.
      if (_disposed || !active) return;
      await _stopWith(SharingPhase.failed, 'Sharing stopped because a location could not be sent. ${error.message}');
      return;
    }
    _uploading = false;
    _count(fix);
    if (phase == SharingPhase.waitingForFix) {
      _set(SharingPhase.sharing);
    } else if (!_disposed) {
      notifyListeners();
    }
    final next = _queued;
    _queued = null;
    if (next != null && active) await _upload(next);
  }

  void _addToTrail(Fix fix) {
    if (trails.isEmpty) trails.add([]);
    trails.last.add(RidePoint(fix.latitude, fix.longitude));
    _trailPoints++;
    while (_trailPoints > _trailLimit) {
      while (trails.first.isEmpty) {
        trails.removeAt(0);
      }
      trails.first.removeAt(0);
      _trailPoints--;
    }
  }

  /// Adds movement to [coveredKm] only when it is larger than the two readings' combined uncertainty, so a rider
  /// standing still does not collect distance from GPS jitter.
  void _count(Fix fix) {
    final anchor = _anchor;
    if (anchor == null) {
      _anchor = fix;
      return;
    }
    final moved = directKm(anchor.latitude, anchor.longitude, fix.latitude, fix.longitude);
    if (moved * 1000 > anchor.accuracyM + fix.accuracyM) {
      coveredKm += moved;
      _anchor = fix;
    }
  }

  /// Stops collection on this phone and revokes the ride consent.
  Future<void> stop() => _stopWith(SharingPhase.off, null);

  Future<void> _stopWith(SharingPhase end, String? message) async {
    final wasSharing = phase != SharingPhase.off && phase != SharingPhase.denied;
    // Cancelling stops delivery at once; waiting for the stream's own cleanup is not needed.
    unawaited(_subscription?.cancel());
    _subscription = null;
    _cancelTimers();
    _queued = null;
    if (!wasSharing) {
      _set(end, message);
      return;
    }
    _set(SharingPhase.stopping, message);
    final revoked = await _revoke();
    if (_disposed) return;
    _set(revoked ? end : SharingPhase.revokeUncertain, revoked ? message
        : '${message == null ? '' : '$message '}Sharing stopped on this phone, but the server did not confirm it. Try again to make sure.');
  }

  Future<bool> _revoke() async {
    try {
      await api.setLocationConsent(communityId, rideId, false);
      return true;
    } on ApiException {
      return false;
    }
  }

  /// Retries the revocation after an unconfirmed stop.
  Future<void> confirmStop() async {
    _set(SharingPhase.stopping, null);
    final revoked = await _revoke();
    if (_disposed) return;
    _set(revoked ? SharingPhase.off : SharingPhase.revokeUncertain,
      revoked ? null : 'Sharing stopped on this phone, but the server did not confirm it. Try again to make sure.');
  }

  @override
  void dispose() {
    _disposed = true;
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    _cancelTimers();
    // Leaving the screen ends sharing; the revocation is attempted after the screen is gone.
    if (phase != SharingPhase.off && phase != SharingPhase.denied) unawaited(_revoke());
    super.dispose();
  }
}
