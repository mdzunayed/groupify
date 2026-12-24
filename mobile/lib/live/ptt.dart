import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import 'ride_signals.dart';

/// Push-to-talk floor-control preview. No voice service is chosen yet (OD-06), so the PTT screen only takes and gives
/// back the ride's single speaker slot: debug and profile builds show it, release builds only with
/// `--dart-define=GROUPIFY_PTT_FLOOR_CONTROL=true`.
const pttFloorControl = bool.fromEnvironment('GROUPIFY_PTT_FLOOR_CONTROL', defaultValue: !kReleaseMode);

/// What the PTT screen shows. These are floor-control states only: nothing is recorded or heard.
enum PttPhase {
  /// The first check of who has the floor has not answered yet.
  loading,

  /// Nobody has the floor.
  idle,

  /// This screen asked for the floor and waits for the answer.
  requesting,

  /// This screen has the floor.
  speaking,

  /// This screen is giving the floor back.
  stopping,

  /// Another rider has the floor.
  listening,

  /// A Leader or Co-leader took the floor from this rider.
  preempted,

  /// This rider's account has the floor from another session: an earlier run of the app, or another device.
  elsewhere,

  /// The last check failed, so who has the floor is not known.
  disconnected,

  /// The ride is no longer open to this rider.
  closed,
}

/// Takes and gives back a ride's push-to-talk floor for one opening of the PTT screen (D3: tap to talk, tap to stop).
///
/// The screen keeps one control session for as long as it is open. While it is open and in the foreground it checks who
/// has the floor every [interval]. Closing the screen or leaving the app gives the floor back. A floor held from another
/// session is shown and can be given back, but is never released without the rider asking.
class PttController extends ChangeNotifier {
  PttController({required this.api, required this.communityId, required this.rideId, required this.role,
    this.interval = const Duration(seconds: 2), this.signals, String? sessionId, DateTime Function()? clock})
      : sessionId = (sessionId ?? newRequestKey()).toLowerCase(), clock = clock ?? DateTime.now {
    _hints = signals?.topics(communityId, rideId).listen((topics) {
      if (_running && (topics.contains(RideTopic.speaker) || topics.contains(RideTopic.ride))) unawaited(refresh());
    });
  }

  final ApiClient api;
  final String communityId;
  final String rideId;

  /// This rider's role in the ride's community. A Leader or Co-leader may interrupt a Member.
  final CommunityRole role;
  final Duration interval;

  /// Ride change hints. While they arrive, the floor is checked on each hint and otherwise only every [hintedInterval].
  final RideSignalFeed? signals;
  static const hintedInterval = Duration(seconds: 10);
  StreamSubscription<Set<RideTopic>>? _hints;
  final String sessionId;
  final DateTime Function() clock;

  /// Who has the floor, as of [checkedAt] or this screen's last answered request.
  FloorHolder? holder;
  DateTime? checkedAt;

  /// Why the last check failed. Cleared by the next successful check.
  ApiException? statusError;

  /// The claim this screen holds.
  FloorControl? held;

  /// Why the last tap did not do what was asked.
  String? problem;

  /// Something that happened while the rider was away, such as the floor being given back when the app left the screen.
  String? notice;

  /// The role of the Leader or Co-leader who took the floor from this rider, while they still have it.
  CommunityRole? interruptedBy;
  String? _interrupter;

  /// Set when the ride is no longer open to this rider.
  String? closed;

  bool _claiming = false;
  bool _releasing = false;
  bool _claimUnanswered = false;
  bool _checking = false;
  bool _checkAgain = false;
  bool _running = false;
  bool _foreground = true;
  bool _disposed = false;
  int _generation = 0;
  Timer? _timer;

  PttPhase get phase {
    if (closed != null) return PttPhase.closed;
    if (_claiming) return PttPhase.requesting;
    if (_releasing) return PttPhase.stopping;
    if (held != null) return PttPhase.speaking;
    if (statusError != null) return PttPhase.disconnected;
    if (checkedAt == null) return PttPhase.loading;
    final current = holder;
    if (current == null) return PttPhase.idle;
    if (current.mine) return PttPhase.elsewhere;
    return interruptedBy != null ? PttPhase.preempted : PttPhase.listening;
  }

  /// A Leader or Co-leader may take the floor from a Member; peers never interrupt each other.
  bool get canInterrupt {
    final current = holder;
    return current != null && !current.mine && current.role == CommunityRole.member && role.canManage;
  }

  /// Whether a tap now asks for the floor.
  bool get canTalk => switch (phase) {
    PttPhase.idle => true,
    PttPhase.listening || PttPhase.preempted => canInterrupt,
    _ => false,
  };

  /// Starts checking who has the floor. Called when the screen opens and when the app returns to the foreground.
  void start() {
    if (_running || _disposed || closed != null) return;
    _running = true;
    _foreground = true;
    _timer = Timer.periodic(interval, (_) {
      final last = checkedAt;
      final hinted = signals?.isLive(rideId) == true && last != null && clock().difference(last) < hintedInterval;
      if (!hinted) unawaited(refresh());
    });
    unawaited(refresh());
  }

  /// The app left the foreground: stop checking and give the floor back, because nothing can be said from the background
  /// (OD-08).
  void pause() {
    _running = false;
    _foreground = false;
    _timer?.cancel();
    _timer = null;
    final hadFloor = held != null;
    // What was known goes stale in the background; the screen checks again when it returns.
    _generation++;
    holder = null;
    checkedAt = null;
    statusError = null;
    problem = null;
    _clearInterruption();
    unawaited(_giveBack().then((released) {
      if (!hadFloor || _disposed) return;
      notice = released ? 'Groupify left the screen, so your floor was given back.'
          : 'Groupify left the screen but could not give your floor back. Tap to stop when the floor shows as yours.';
      _notify();
    }));
    _notify();
  }

  /// Checks who has the floor now.
  Future<void> refresh() async {
    if (_disposed || closed != null) return;
    if (_checking) {
      // A check already on its way may predate the latest tap; run one more after it.
      _checkAgain = true;
      return;
    }
    _checking = true;
    final generation = _generation;
    try {
      final current = await api.floor(communityId, rideId);
      if (_disposed || generation != _generation) return;
      _apply(current);
      checkedAt = clock();
      statusError = null;
    } on ApiException catch (error) {
      if (_disposed || generation != _generation) return;
      final reason = _closedReason(error, onRead: true);
      if (reason != null) {
        _close(reason);
      } else {
        statusError = error;
      }
    } finally {
      _checking = false;
    }
    _notify();
    if (_checkAgain) {
      _checkAgain = false;
      await refresh();
    }
  }

  /// Tap to talk: asks for the floor with this screen's session.
  Future<void> talk() async {
    if (!canTalk || _claiming || _releasing || _disposed) return;
    _claiming = true;
    problem = null;
    notice = null;
    _notify();
    var check = false;
    try {
      final result = await api.claimFloor(communityId, rideId, sessionId);
      if (_disposed || !_foreground) {
        // The screen closed, or the app left it, while the answer was on its way.
        unawaited(_release(result.control!));
        return;
      }
      _generation++;
      held = result.control;
      holder = result;
      _clearInterruption();
      _claimUnanswered = false;
      statusError = null;
    } on ApiException catch (error) {
      if (_disposed) return;
      _generation++;
      check = true;
      switch (error.kind) {
        case ApiFailure.conflict:
          // Someone has the floor, or the ride is no longer active: the check that follows tells which.
          problem = 'Someone else has the floor. Wait until it is free.';
        case ApiFailure.network || ApiFailure.unavailable || ApiFailure.rateLimited || ApiFailure.protocol:
          // The claim may have reached the server; the next check shows whether this screen has the floor.
          _claimUnanswered = true;
          problem = 'Groupify did not answer, so it is not known whether you have the floor. Checking…';
        default:
          final reason = _closedReason(error, onRead: false);
          if (reason != null) {
            _close(reason);
            check = false;
          } else {
            problem = error.kind == ApiFailure.authentication ? 'Your session ended. Sign in again.' : error.message;
          }
      }
    } finally {
      _claiming = false;
      _notify();
    }
    if (check) await refresh();
  }

  /// Tap to stop: gives back the floor this screen holds, or one this rider's account holds from another session.
  Future<void> stop() async {
    final control = held ?? (phase == PttPhase.elsewhere ? holder?.control : null);
    if (control == null || _releasing || _claiming || _disposed) return;
    _releasing = true;
    problem = null;
    notice = null;
    _notify();
    var check = true;
    try {
      // False means the floor had already changed hands or been given back; either way this claim is over.
      await api.releaseFloor(communityId, rideId, control);
      if (_disposed) return;
      _generation++;
      if (held == control) held = null;
      if (holder?.control == control) holder = null;
    } on ApiException catch (error) {
      if (_disposed) return;
      final reason = _closedReason(error, onRead: false);
      if (reason != null) {
        _close(reason);
        check = false;
      } else {
        problem = 'The floor was not given back: ${error.kind == ApiFailure.network ? 'no connection to Groupify' : 'Groupify did not confirm it'}. '
            'Tap to stop again.';
      }
    } finally {
      _releasing = false;
      _notify();
    }
    if (check) await refresh();
  }

  void _apply(FloorHolder? current) {
    final control = current?.control;
    if (control != null && control.sessionId == sessionId) {
      // This screen has the floor, including after a claim that got no answer.
      held = control;
      if (_claimUnanswered) problem = null;
    } else {
      if (held != null && current != null && !current.mine && current.role.canManage && !role.canManage) {
        interruptedBy = current.role;
        _interrupter = current.accountId;
      } else if (held != null && current == null) {
        notice = 'Your floor was given back from another session of your account.';
      }
      if (_claimUnanswered) problem = 'You do not have the floor. Tap to talk to try again.';
      held = null;
    }
    _claimUnanswered = false;
    if (_interrupter != null && current?.accountId != _interrupter) _clearInterruption();
    holder = current;
  }

  void _clearInterruption() {
    interruptedBy = null;
    _interrupter = null;
  }

  /// Gives back the floor this screen holds, or one an unanswered claim may have taken. Returns false when Groupify
  /// could not be told; the floor then shows as this rider's on the next check or open.
  Future<bool> _giveBack() async {
    final control = held;
    if (control != null) {
      held = null;
      _generation++;
      return _release(control);
    }
    if (_claimUnanswered) {
      _claimUnanswered = false;
      try {
        final current = await api.floor(communityId, rideId);
        final mine = current?.control;
        if (mine != null && mine.sessionId == sessionId) return await _release(mine);
      } on ApiException {
        return false;
      }
    }
    return true;
  }

  Future<bool> _release(FloorControl control) async {
    try {
      await api.releaseFloor(communityId, rideId, control);
      return true;
    } on ApiException {
      return false;
    }
  }

  String? _closedReason(ApiException error, {required bool onRead}) => switch (error.kind) {
    ApiFailure.forbidden => 'You are no longer on this ride, so push-to-talk is closed.',
    ApiFailure.notFound => 'This ride is no longer available to you.',
    ApiFailure.conflict when onRead => 'This ride has ended, so push-to-talk is closed.',
    _ => null,
  };

  void _close(String reason) {
    closed = reason;
    held = null;
    holder = null;
    problem = null;
    _clearInterruption();
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _running = false;
    _timer?.cancel();
    unawaited(_hints?.cancel());
    unawaited(_giveBack());
    super.dispose();
  }
}
