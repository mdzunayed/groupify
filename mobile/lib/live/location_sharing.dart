import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../widgets/common.dart' show directKm;
import 'adaptive_location.dart';
import 'location_queue.dart';

/// One reading from the device.
class Fix {
  const Fix({required this.latitude, required this.longitude, required this.accuracyM, required this.capturedAt, this.speedMps});
  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime capturedAt;

  /// Speed over ground in m/s, when the device reported one.
  final double? speedMps;
}

enum PermissionResult { granted, denied, deniedForever, serviceOff, unavailable }

/// Where fixes come from; the device by default, a fake in tests.
abstract class PositionSource {
  Future<PermissionResult> requestPermission();

  /// Readings as the rider moves. [saving] asks for the battery-saving profile: balanced accuracy and about one reading
  /// a minute instead of full accuracy every 10 s or 10 m.
  Stream<Fix> watch({bool saving = false});

  /// One fresh reading now, for a rider who is standing still and so gets no new readings from [watch].
  Future<Fix> current();

  /// Whether readings keep coming while Groupify is in the background. On Android each watch runs in a location
  /// foreground service with a notification ([ADR-080](../../../docs/01-architecture/architecture-decisions/ADR-080-android-background-location.md)),
  /// so the live screen keeps sharing when the rider leaves it. Android does not let such a service start while the app
  /// is in the background, so [LocationSharing] keeps one watch running and does not restart it there.
  bool get background;
}

/// Device location: full accuracy about every 10 s or 10 m, or balanced accuracy about once a minute while saving
/// battery. Intervals are hints to the device; [LocationSharing] spaces the points it sends itself. On Android the watch
/// runs in a foreground service with an ongoing notification, so it carries on with the screen off.
class DevicePositionSource implements PositionSource {
  const DevicePositionSource();

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// The notification Android shows for as long as the location is shared. It cannot be swiped away; Stop on the live
  /// screen ends it.
  static const notification = ForegroundNotificationConfig(
    notificationTitle: 'Groupify is sharing your location',
    notificationText: 'Riders on your ride can see where you are. Open Groupify to stop sharing.',
    notificationChannelName: 'Ride location sharing',
    notificationIcon: AndroidResource(name: 'ic_launcher_foreground', defType: 'mipmap'),
    enableWakeLock: true,
    setOngoing: true,
  );

  @override
  bool get background => _android;

  static const _notifications = MethodChannel('groupify/notifications');

  @override
  Future<PermissionResult> requestPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return PermissionResult.serviceOff;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    final granted = permission == LocationPermission.whileInUse || permission == LocationPermission.always;
    if (granted && _android) {
      // Android 13+ asks before the sharing notification can show. Sharing goes ahead either way.
      try { await _notifications.invokeMethod<bool>('request'); } catch (_) {}
    }
    return switch (permission) {
      LocationPermission.whileInUse || LocationPermission.always => PermissionResult.granted,
      LocationPermission.deniedForever => PermissionResult.deniedForever,
      _ => PermissionResult.denied,
    };
  }

  @override
  Stream<Fix> watch({bool saving = false}) {
    final accuracy = saving ? LocationAccuracy.medium : LocationAccuracy.high;
    final distance = saving ? 0 : 10;
    final settings = _android
        ? AndroidSettings(accuracy: accuracy, distanceFilter: distance,
            intervalDuration: saving ? const Duration(seconds: 60) : const Duration(seconds: 10),
            foregroundNotificationConfig: notification)
        : LocationSettings(accuracy: accuracy, distanceFilter: distance);
    // A reading can be briefly unavailable (indoors, a tunnel, a browser between readings); the watch carries on, so
    // only a withdrawn permission or switched-off location ends it.
    return Geolocator.getPositionStream(locationSettings: settings)
        .handleError((Object _) {}, test: (error) => error is! PermissionDeniedException && error is! LocationServiceDisabledException)
        .map(_fix);
  }

  @override
  Future<Fix> current() async => _fix(await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20))));

  static Fix _fix(Position p) => Fix(latitude: p.latitude, longitude: p.longitude, accuracyM: p.accuracy, capturedAt: p.timestamp,
    speedMps: p.hasSpeed ? p.speed : null);
}

enum SharingPhase {
  /// Not sharing.
  off,
  /// Asking the OS for permission and the server for consent.
  starting,
  /// Permission was refused, so nothing was sent and consent was not granted.
  denied,
  /// Consent granted, no location has reached the server yet.
  waitingForFix,
  /// At least one location reached the server.
  sharing,
  /// The service could not be reached. The location watch is paused and the locations not yet sent wait on this phone;
  /// they are tried again every 15 s for up to 5 minutes, and sharing carries on once they are all sent.
  paused,
  /// Collection stopped after a failure.
  failed,
  /// Stopping, deleting the waiting locations and revoking consent.
  stopping,
  /// Stopped on the phone, but the server did not confirm the revocation, or waiting locations could not be deleted.
  revokeUncertain,
}

/// Shares this rider's position on one active ride while the live screen is open: explicit start, OS permission,
/// separate ride consent, then every location is saved on the phone before it is sent and removed once the server
/// stored it ([ADR-064](../../../docs/01-architecture/architecture-decisions/ADR-064-flutter-location-outage-and-battery.md)).
/// When the service cannot be reached, collection pauses while the saved locations are retried for up to five minutes;
/// any other failure stops collection rather than pretending to sync.
class LocationSharing extends ChangeNotifier {
  /// [identity] is the signed-in account. With it, waiting locations are kept in encrypted storage under that account,
  /// so they survive the app being closed unexpectedly and leave with the account's other data; without it they are
  /// kept in memory only.
  ///
  /// The checks for retries, quiet riders and the battery-saving probe run every [tick]; tests shorten it.
  LocationSharing({required this.api, required this.communityId, required this.rideId,
    this.source = const DevicePositionSource(), String? identity, LocationQueue? queue, DateTime Function()? clock,
    Duration tick = retryEvery})
      : queue = queue ?? (identity == null ? MemoryLocationQueue() : LocationQueue.platform()),
        _scope = '${identity ?? 'local'}.$communityId.$rideId',
        _clock = clock ?? DateTime.now,
        _tickEvery = tick;

  final ApiClient api;
  final String communityId;
  final String rideId;
  final PositionSource source;
  final LocationQueue queue;
  final String _scope;
  final DateTime Function() _clock;
  final Duration _tickEvery;

  /// Readings this coarse are not sent (the API accepts up to 10 km, which says nothing useful about a rider).
  static const maxAccuracyM = 1000.0;

  /// Readings from just after the grant are skipped, so a phone clock a little behind the server's is not rejected.
  /// A fresh reading is asked for once the margin has passed.
  static const grantMargin = Duration(seconds: 2);

  /// A rider standing still gets no new readings, so after this long without one a fresh reading is asked for. It
  /// keeps a waiting rider's position current for the group.
  static const quietAfter = Duration(seconds: 60);

  /// How often waiting locations are tried again while paused, and how long they are tried before sharing stops.
  static const retryEvery = Duration(seconds: 15);
  static const pauseLimit = Duration(minutes: 5);

  /// The least time between two locations that are sent, at full accuracy and while saving battery. The device delivers
  /// readings more often than this (every 10 m on iPhone), and the group needs no more.
  static const minGap = Duration(seconds: 9);
  static const savingGap = Duration(seconds: 55);

  SharingPhase phase = SharingPhase.off;
  String? problem;
  /// The latest usable reading from this phone, sent or not.
  Fix? lastFix;

  /// The latest location the server stored, and when it stored it.
  Fix? lastSent;
  DateTime? lastReceivedAt;

  /// Straight-line distance between this phone's sent points while sharing on this screen.
  double coveredKm = 0;

  /// The points the server stored, one list per sharing session on this screen, for drawing the rider's own trail.
  final List<List<RidePoint>> trails = [];
  static const _trailLimit = 5000;
  int _trailPoints = 0;

  StreamSubscription<Fix>? _subscription;
  Timer? _tick;
  Timer? _afterMargin;
  bool _marginRetried = false;
  bool _reading = false;
  DateTime? _lastReading;
  DateTime? _grantedAt;
  Fix? _anchor;
  bool _disposed = false;

  /// Locations saved on this phone and not yet stored by the server, oldest first.
  final List<QueuedPoint> _pending = [];
  /// Locations an earlier, interrupted session left on this phone.
  final Set<String> _replayed = {};
  /// The latest write of [_pending]; writes run one after another so an older list never replaces a newer one.
  Future<void> _saved = Future<void>.value();
  /// Counts starts and stops, so work begun for an earlier session is ignored when it finishes.
  int _run = 0;
  int? _flushing;
  /// Counts watches, so a replaced watch that has not started yet never does.
  int _watches = 0;
  DateTime? _pausedSince;
  DateTime? _lastQueuedAt;
  AdaptiveLocation _adaptive = AdaptiveLocation.initial;

  /// Whether Groupify is in the background while this keeps sharing ([PositionSource.background]).
  bool _hidden = false;

  /// The profile the running watch asked for: true for battery saving. Null while no watch runs.
  bool? _watchSaving;

  bool get active => phase == SharingPhase.starting || phase == SharingPhase.waitingForFix || phase == SharingPhase.sharing ||
      phase == SharingPhase.paused;

  bool get _collecting => phase == SharingPhase.waitingForFix || phase == SharingPhase.sharing;

  /// How many locations wait on this phone to be sent.
  int get waiting => _pending.length;

  /// Whether the battery-saving profile is on, because the rider has been standing still.
  bool get saving => _collecting && _adaptive.saving;

  /// Whether waiting locations survive the app being closed (not in a browser).
  bool get persistent => queue.persistent;

  void _set(SharingPhase next, [String? message]) {
    phase = next;
    problem = message;
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (active || phase == SharingPhase.stopping) return;
    final run = ++_run;
    bool stale() => _disposed || run != _run;
    _set(SharingPhase.starting);
    PermissionResult permission;
    try {
      permission = await source.requestPermission();
    } catch (_) {
      permission = PermissionResult.unavailable;
    }
    if (stale()) return;
    if (permission != PermissionResult.granted) {
      // Locations an interrupted session left behind are not kept for a rider who no longer allows location.
      unawaited(_discard());
      _set(SharingPhase.denied, switch (permission) {
        PermissionResult.serviceOff => 'Location is turned off on this device. Turn it on, then try again.',
        PermissionResult.unavailable => 'This device cannot give Groupify its location, so nothing was shared.',
        PermissionResult.deniedForever => 'Location permission is blocked for Groupify. Allow it in the system settings, then try again.',
        _ => 'Location permission was not given, so nothing was shared.',
      });
      return;
    }
    List<QueuedPoint> saved;
    try {
      saved = await queue.read(_scope);
      // Locations left by an interrupted session are sent only while that consent still stands; once it was withdrawn
      // the server would refuse them, and the rider did not agree to share them again.
      if (saved.isNotEmpty && !await api.locationConsent(communityId, rideId)) {
        await queue.write(_scope, const []);
        saved = const [];
      }
    } on ApiException catch (error) {
      if (!stale()) _set(SharingPhase.failed, 'Sharing could not start. ${error.message}');
      return;
    } catch (_) {
      if (!stale()) _set(SharingPhase.failed, 'This phone could not open the locations it saved, so nothing was shared.');
      return;
    }
    if (stale()) return;
    try {
      await api.setLocationConsent(communityId, rideId, true);
    } on ApiException catch (error) {
      // The grant may have reached the server before the failure; taking it back is always allowed.
      unawaited(_revoke());
      if (!stale()) _set(SharingPhase.failed, 'Sharing could not start. ${error.message}');
      return;
    }
    if (stale()) {
      // Stopped while consent was being granted: take it back.
      unawaited(_revoke());
      return;
    }
    _pending
      ..clear()
      ..addAll(saved);
    _replayed
      ..clear()
      ..addAll(saved.map((point) => point.sampleId));
    _grantedAt = _clock();
    _marginRetried = false;
    _anchor = null;
    lastFix = null;
    lastSent = null;
    lastReceivedAt = null;
    _lastQueuedAt = null;
    _pausedSince = null;
    _adaptive = AdaptiveLocation.initial;
    if (trails.isEmpty || trails.last.isNotEmpty) trails.add([]);
    _set(SharingPhase.waitingForFix);
    _watch();
    _tick = Timer.periodic(_tickEvery, (_) => _onTick());
    if (_pending.isNotEmpty) unawaited(_flush());
  }

  /// Groupify left the screen while sharing goes on in the background ([PositionSource.background]). The running watch is
  /// kept as it is from now on: battery saving still spaces the points sent, but the device keeps the profile it had.
  void enterBackground() => _hidden = true;

  /// Groupify is on screen again: a watch whose profile fell behind while in the background is brought up to date.
  void enterForeground() {
    _hidden = false;
    if (_collecting && (_subscription == null || _watchSaving != _adaptive.saving)) _watch();
  }

  /// Restarts the watch with the current profile, unless Groupify is in the background and a watch is running: Android
  /// does not let a location service start from the background, so there the running one is kept.
  void _rewatch() {
    if (_hidden && _subscription != null) return;
    _watch();
  }

  /// Watches the device with the current accuracy profile, replacing any earlier watch.
  void _watch() {
    final previous = _subscription;
    _subscription = null;
    _watchSaving = null;
    _lastReading = _clock();
    final watch = ++_watches;
    void listen() {
      if (watch != _watches || _disposed || !_collecting) return;
      _watchSaving = _adaptive.saving;
      _subscription = source.watch(saving: _adaptive.saving).listen(_onFix, onError: (Object _) {
        unawaited(_stopWith(SharingPhase.failed, 'Location permission was withdrawn or location was turned off, so sharing stopped.'));
      });
    }
    if (previous == null) {
      listen();
    } else {
      // A device stream that is delivering a reading ends only once that delivery is over, and until then the device
      // hands back the same stream with the earlier settings; so the new watch starts after the old one has ended.
      unawaited(previous.cancel().catchError((Object _) {}).whenComplete(listen));
    }
  }

  void _onTick() {
    if (_disposed) return;
    final now = _clock();
    if (phase == SharingPhase.paused) {
      if (now.difference(_pausedSince!) >= pauseLimit) {
        unawaited(_stopWith(SharingPhase.failed,
          'The connection did not come back within 5 minutes, so sharing stopped and the locations waiting on this phone were deleted.'));
      } else {
        unawaited(_flush());
      }
      return;
    }
    if (!_collecting) return;
    if (_adaptive.shouldProbe(now)) {
      // After a while at the saving profile, a full-accuracy watch checks whether the rider has started moving.
      _adaptive = AdaptiveLocation.probing(now);
      _rewatch();
      if (!_disposed) notifyListeners();
    } else if (now.difference(_lastReading!) >= quietAfter) {
      unawaited(_readNow());
    }
  }

  /// Asks the device for one fresh reading.
  Future<void> _readNow() async {
    if (_reading || !_collecting || _disposed) return;
    _reading = true;
    try {
      final fix = await source.current();
      if (_collecting && !_disposed) _onFix(fix);
    } catch (_) {
      // No reading now; the stream, or the next quiet check, may still give one.
    } finally {
      _reading = false;
    }
  }

  void _cancelTimers() {
    _tick?.cancel();
    _tick = null;
    _afterMargin?.cancel();
    _afterMargin = null;
  }

  void _onFix(Fix fix) {
    if (!_collecting) return;
    final now = _clock();
    _lastReading = now;
    if (fix.accuracyM.isNaN || fix.accuracyM < 0 || fix.accuracyM > maxAccuracyM) return;
    _use(fix, now);
    // The profile changes after the reading was used, so the reading that shows the rider stopped is still sent.
    _adapt(fix, now);
  }

  /// Shows [fix] as this rider's position and, spaced out, saves and sends it.
  void _use(Fix fix, DateTime now) {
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
    // The server keeps milliseconds, so the saved copy is exactly what is sent, again and again if need be.
    final captured = DateTime.parse(canonicalInstant(fix.capturedAt.isAfter(now) ? now : fix.capturedAt));
    final reading = Fix(latitude: fix.latitude, longitude: fix.longitude, accuracyM: fix.accuracyM, capturedAt: captured,
      speedMps: fix.speedMps);
    lastFix = reading;
    if (!_disposed) notifyListeners();
    final previous = _lastQueuedAt;
    final gap = _adaptive.saving ? savingGap : minGap;
    // A reading from before the last one sent (a phone clock set back) starts the spacing again.
    if (previous != null && !captured.isBefore(previous) && captured.difference(previous) < gap) return;
    _lastQueuedAt = captured;
    double round(double v, int places) => double.parse(v.toStringAsFixed(places));
    unawaited(_enqueue(QueuedPoint(sampleId: newRequestKey(), capturedAt: captured, latitude: round(fix.latitude, 6),
      longitude: round(fix.longitude, 6), accuracyM: round(fix.accuracyM, 2))));
  }

  /// Moves between full accuracy and the battery-saving profile as the rider stops and starts.
  void _adapt(Fix fix, DateTime now) {
    final next = _adaptive.next(fix.speedMps, fix.accuracyM, now);
    final changed = next.saving != _adaptive.saving;
    _adaptive = next;
    if (changed) _rewatch();
  }

  /// Saves [point] on the phone, then sends it.
  Future<void> _enqueue(QueuedPoint point) async {
    final run = _run;
    if (_pending.length >= LocationQueue.maxPoints) {
      await _stopWith(SharingPhase.failed,
        'Sharing stopped because ${LocationQueue.maxPoints} locations were waiting to be sent from this phone.');
      return;
    }
    _pending.add(point);
    if (!await _persisted(run)) return;
    if (run == _run) unawaited(_flush());
  }

  /// Writes the waiting locations, after any earlier write.
  Future<void> _persist() {
    final snapshot = List.of(_pending);
    final write = _saved.then((_) => queue.write(_scope, snapshot));
    _saved = write.catchError((Object _) {});
    return write;
  }

  /// Saves the waiting locations; a phone that cannot save them stops sharing, since it can no longer keep its promise
  /// to retry or delete them.
  Future<bool> _persisted(int run) async {
    try {
      await _persist();
      return true;
    } catch (_) {
      if (run == _run && !_disposed) await _stopWith(SharingPhase.failed, 'This phone could not save your location, so sharing stopped.');
      return false;
    }
  }

  /// Sends the waiting locations oldest first, one at a time, each with its own sample id, so an unclear answer can be
  /// repeated without the server storing a second copy.
  Future<void> _flush() async {
    final run = _run;
    if (_flushing == run || _disposed || !(_collecting || phase == SharingPhase.paused)) return;
    _flushing = run;
    try {
      while (run == _run && !_disposed && _pending.isNotEmpty) {
        // A location is sent only once it is saved on the phone.
        await _saved;
        if (run != _run || _disposed || _pending.isEmpty) return;
        final point = _pending.first;
        DateTime receivedAt;
        try {
          receivedAt = await api.uploadLocation(communityId, rideId, sampleId: point.sampleId, capturedAt: point.capturedAt,
            latitude: point.latitude, longitude: point.longitude, accuracyM: point.accuracyM);
        } on ApiException catch (error) {
          if (run != _run || _disposed) return;
          if (error.kind == ApiFailure.network || error.kind == ApiFailure.unavailable || error.kind == ApiFailure.rateLimited) {
            _pause();
            return;
          }
          if (_replayed.contains(point.sampleId) && (error.kind == ApiFailure.invalid || error.kind == ApiFailure.conflict)) {
            // A location from an interrupted session that the server no longer takes is dropped, not retried.
            _pending.removeAt(0);
            _replayed.remove(point.sampleId);
            if (!await _persisted(run)) return;
            continue;
          }
          await _stopWith(SharingPhase.failed, 'Sharing stopped because a location could not be sent. ${error.message}');
          return;
        }
        if (run != _run || _disposed) return;
        _pending.removeAt(0);
        _replayed.remove(point.sampleId);
        final sent = Fix(latitude: point.latitude, longitude: point.longitude, accuracyM: point.accuracyM, capturedAt: point.capturedAt);
        lastSent = sent;
        lastReceivedAt = receivedAt;
        _addToTrail(sent);
        _count(sent);
        if (phase == SharingPhase.waitingForFix) {
          _set(SharingPhase.sharing);
        } else {
          notifyListeners();
        }
        if (!await _persisted(run)) return;
      }
      if (run == _run && !_disposed && phase == SharingPhase.paused && _pending.isEmpty) _resume();
    } finally {
      if (_flushing == run) _flushing = null;
    }
  }

  /// Stops the location watch and keeps the waiting locations for the retries. A watch that can run in the background is
  /// kept, since it keeps Groupify running for the retries and could not be started again from the background; its
  /// readings are not used while paused.
  void _pause() {
    if (!source.background) {
      unawaited(_subscription?.cancel());
      _subscription = null;
      _watchSaving = null;
    }
    _afterMargin?.cancel();
    _afterMargin = null;
    _pausedSince ??= _clock();
    _set(SharingPhase.paused);
  }

  /// Everything waiting was sent: watch the device again, at full accuracy since the rider may have moved meanwhile.
  void _resume() {
    _pausedSince = null;
    _adaptive = AdaptiveLocation.initial;
    _set(lastSent == null ? SharingPhase.waitingForFix : SharingPhase.sharing);
    if (_subscription == null || _watchSaving != _adaptive.saving) _rewatch();
  }

  /// Tries the waiting locations again now, instead of at the next retry.
  Future<void> retryNow() async {
    if (phase == SharingPhase.paused) await _flush();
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

  /// Stops collection on this phone, deletes the locations waiting on it and revokes the ride consent.
  Future<void> stop() => _stopWith(SharingPhase.off, null);

  Future<void> _stopWith(SharingPhase end, String? message) async {
    final wasSharing = phase != SharingPhase.off && phase != SharingPhase.denied;
    _run++;
    // Cancelling stops delivery at once; waiting for the stream's own cleanup is not needed.
    unawaited(_subscription?.cancel());
    _subscription = null;
    _watchSaving = null;
    _hidden = false;
    _cancelTimers();
    _pausedSince = null;
    if (!wasSharing) {
      _set(end, message);
      return;
    }
    _set(SharingPhase.stopping, message);
    final cleared = await _discard();
    final revoked = await _revoke();
    if (_disposed) return;
    _finish(end, message, cleared: cleared, revoked: revoked);
  }

  void _finish(SharingPhase end, String? message, {required bool cleared, required bool revoked}) {
    if (cleared && revoked) {
      _set(end, message);
      return;
    }
    _set(SharingPhase.revokeUncertain, [
      ?message,
      if (!revoked) 'Sharing stopped on this phone, but the server did not confirm it.',
      if (!cleared) 'Locations waiting on this phone could not be deleted.',
      'Try again to make sure.',
    ].join(' '));
  }

  /// Deletes the waiting locations, on the phone too. Returns whether the phone confirmed it.
  Future<bool> _discard() async {
    _pending.clear();
    _replayed.clear();
    try {
      await _persist();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _revoke() async {
    try {
      await api.setLocationConsent(communityId, rideId, false);
      return true;
    } on ApiException {
      return false;
    }
  }

  /// Retries the cleanup after an unconfirmed stop.
  Future<void> confirmStop() async {
    _set(SharingPhase.stopping, null);
    final cleared = await _discard();
    final revoked = await _revoke();
    if (_disposed) return;
    _finish(SharingPhase.off, null, cleared: cleared, revoked: revoked);
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    _cancelTimers();
    // Leaving the screen ends sharing; the cleanup is attempted after the screen is gone.
    if (phase != SharingPhase.off && phase != SharingPhase.denied) {
      unawaited(_discard());
      unawaited(_revoke());
    }
    super.dispose();
  }
}
