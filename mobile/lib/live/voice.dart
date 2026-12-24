import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart';

/// What the voice engine reports.
sealed class VoiceEvent {
  const VoiceEvent();
}

/// Joined the channel (or rejoined after a drop).
class VoiceConnected extends VoiceEvent {
  const VoiceConnected();
}

/// Lost the channel; the engine keeps trying.
class VoiceDisconnected extends VoiceEvent {
  const VoiceDisconnected();
}

/// The token or one of its rights is about to run out.
class VoiceTokenExpiring extends VoiceEvent {
  const VoiceTokenExpiring();
}

/// How loud the phone hears the channel (`remote`) or the rider's own microphone, 0 to 255; -1 when this report says
/// nothing about it.
class VoiceLevel extends VoiceEvent {
  const VoiceLevel({required this.remote, required this.local});
  final int remote;
  final int local;
}

/// The engine gave up on the channel; it has to be joined again.
class VoiceFailed extends VoiceEvent {
  const VoiceFailed();
}

/// The phone's voice engine: Agora on phones, a fake in tests.
abstract class VoiceTransport {
  Stream<VoiceEvent> get events;

  /// Asks for the microphone. True when it may be used.
  Future<bool> requestMicrophone();

  /// Joins [token]'s channel to listen.
  Future<void> join(VoiceToken token);

  /// Hands the engine a fresh token for the same channel.
  Future<void> renew(VoiceToken token);

  /// Sends the microphone (true) or only listens (false).
  Future<void> setTalking(bool talking);

  Future<void> leave();
}

enum VoiceStatus {
  /// The server has no voice service, or this phone cannot use it: the screen is floor control only.
  unavailable,

  /// Not joined yet, or joining.
  connecting,

  /// In the channel, hearing whoever has the floor.
  listening,

  /// Sending this rider's voice.
  talking,

  /// The channel was lost or a token could not be had; it keeps trying.
  trouble,
}

/// Push-to-talk audio for one opening of the PTT screen (ADR-084). It joins the ride's channel to listen, and sends the
/// microphone only while the screen's control session holds the floor: the server grants the right to publish for 30
/// seconds at a time and only to the holder, so the token is renewed every 20 seconds while talking. Everything it hears
/// comes from Agora; it makes no numbers up.
class PttVoice extends ChangeNotifier {
  PttVoice({required this.api, required this.transport, required this.communityId, required this.rideId,
    required this.sessionId, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ApiClient api;
  final VoiceTransport transport;
  final String communityId;
  final String rideId;
  final String sessionId;
  final DateTime Function() _clock;

  static const talkingRenewal = Duration(seconds: 20);
  static const listeningMargin = Duration(minutes: 1);

  VoiceStatus status = VoiceStatus.connecting;

  /// Loudness of the channel and of this rider's microphone, 0 to 255, from the engine.
  int remoteLevel = 0;
  int localLevel = 0;

  /// Why talking did not start, for the screen.
  String? problem;

  bool _wantTalking = false;
  bool _talking = false;
  bool _joined = false;
  bool _active = false;
  bool _disposed = false;
  bool _microphone = false;
  Timer? _renewal;
  StreamSubscription<VoiceEvent>? _events;
  Future<void> _queue = Future<void>.value();

  bool get available => status != VoiceStatus.unavailable;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Runs voice steps one after another, so a quick tap and stop cannot overtake each other.
  Future<void> _run(Future<void> Function() step) => _queue = _queue.then((_) => step()).catchError((Object _) {});

  /// Joins the channel. Called when the screen opens or the app returns to it.
  Future<void> start() {
    if (_active || _disposed || status == VoiceStatus.unavailable) return Future.value();
    _active = true;
    return _run(_join);
  }

  Future<void> _join() async {
    if (!_active || _disposed) return;
    status = VoiceStatus.connecting;
    _notify();
    VoiceToken token;
    try {
      token = await api.voiceToken(communityId, rideId, sessionId);
    } on ApiException catch (error) {
      if (error.kind == ApiFailure.unavailable && error.status == 503) {
        // No voice service on the server: the screen stays floor control only.
        status = VoiceStatus.unavailable;
        _active = false;
      } else {
        status = VoiceStatus.trouble;
        _schedule(const Duration(seconds: 15));
      }
      _notify();
      return;
    }
    if (!_active || _disposed) return;
    _events ??= transport.events.listen(_event);
    try {
      await transport.join(token);
      _joined = true;
    } catch (_) {
      status = VoiceStatus.trouble;
      _schedule(const Duration(seconds: 15));
      _notify();
      return;
    }
    _scheduleFor(token);
    if (_wantTalking) await _startTalking(token);
  }

  /// Sends or stops sending the rider's voice. The screen calls this whenever it holds the floor or stops holding it.
  void sync({required bool holdsFloor}) {
    if (holdsFloor == _wantTalking || status == VoiceStatus.unavailable) return;
    _wantTalking = holdsFloor;
    unawaited(_run(holdsFloor ? () => _startTalking(null) : _stopTalking));
  }

  /// Asks for the microphone before the rider takes the floor. True when voice is off (floor control needs no microphone).
  Future<bool> ensureMicrophone() async {
    if (status == VoiceStatus.unavailable || _microphone) return true;
    try {
      _microphone = await transport.requestMicrophone();
    } catch (_) {
      _microphone = false;
    }
    if (!_microphone) {
      problem = 'Groupify needs the microphone for push-to-talk. Allow it in the phone\'s settings to talk.';
      _notify();
    }
    return _microphone;
  }

  Future<void> _startTalking(VoiceToken? given) async {
    if (!_wantTalking || !_joined || _disposed) return;
    VoiceToken token;
    try {
      token = given ?? await api.voiceToken(communityId, rideId, sessionId);
    } on ApiException {
      problem = 'Groupify could not connect your voice. Riders may not hear you.';
      _notify();
      _schedule(const Duration(seconds: 5));
      return;
    }
    if (!_wantTalking || _disposed) return;
    if (!token.canPublish) {
      // The floor changed hands between the claim and this answer.
      await transport.renew(token);
      _scheduleFor(token);
      return;
    }
    await transport.renew(token);
    await transport.setTalking(true);
    _talking = true;
    problem = null;
    status = VoiceStatus.talking;
    _scheduleFor(token);
    _notify();
  }

  Future<void> _stopTalking() async {
    if (!_talking) return;
    _talking = false;
    localLevel = 0;
    try {
      await transport.setTalking(false);
    } catch (_) {}
    if (status == VoiceStatus.talking) status = VoiceStatus.listening;
    _notify();
  }

  /// Renews the token: while talking, before the 30-second right to publish runs out; otherwise before the token does.
  void _scheduleFor(VoiceToken token) {
    final wait = _talking || _wantTalking
        ? talkingRenewal
        : token.expiresAt.difference(_clock()) - listeningMargin;
    _schedule(wait < const Duration(seconds: 5) ? const Duration(seconds: 5) : wait);
  }

  void _schedule(Duration wait) {
    _renewal?.cancel();
    if (!_active || _disposed) return;
    _renewal = Timer(wait, () => unawaited(_run(_refresh)));
  }

  Future<void> _refresh() async {
    if (!_active || _disposed) return;
    if (!_joined) return _join();
    VoiceToken token;
    try {
      token = await api.voiceToken(communityId, rideId, sessionId);
    } on ApiException {
      _schedule(const Duration(seconds: 5));
      return;
    }
    if (!_active || _disposed) return;
    try {
      await transport.renew(token);
    } catch (_) {}
    if (_talking && !token.canPublish) {
      // The floor is gone: stop sending at once rather than when the right runs out.
      await _stopTalking();
    } else if (_wantTalking && !_talking && token.canPublish) {
      await _startTalking(token);
      return;
    }
    _scheduleFor(token);
  }

  void _event(VoiceEvent event) {
    switch (event) {
      case VoiceConnected():
        status = _talking ? VoiceStatus.talking : VoiceStatus.listening;
      case VoiceDisconnected():
        status = VoiceStatus.trouble;
        remoteLevel = 0;
        localLevel = 0;
      case VoiceFailed():
        status = VoiceStatus.trouble;
        remoteLevel = 0;
        localLevel = 0;
        unawaited(_run(_rejoinLater));
      case VoiceTokenExpiring():
        unawaited(_run(_refresh));
      case VoiceLevel(:final remote, :final local):
        if (remote >= 0) remoteLevel = remote;
        if (local >= 0) localLevel = _talking ? local : 0;
    }
    _notify();
  }

  /// Leaves the failed channel and joins it again in 15 seconds, sending again if the floor is still this screen's.
  Future<void> _rejoinLater() async {
    if (!_joined || !_active || _disposed) return;
    _joined = false;
    _talking = false;
    try {
      await transport.leave();
    } catch (_) {}
    _schedule(const Duration(seconds: 15));
  }

  /// Leaves the channel. Called when the screen closes or the app leaves it.
  Future<void> stop() {
    _active = false;
    _wantTalking = false;
    _renewal?.cancel();
    _renewal = null;
    return _run(() async {
      _talking = false;
      remoteLevel = 0;
      localLevel = 0;
      if (_joined) {
        _joined = false;
        try {
          await transport.leave();
        } catch (_) {}
      }
      if (status != VoiceStatus.unavailable) status = VoiceStatus.connecting;
      _notify();
    });
  }

  @override
  void dispose() {
    unawaited(stop());
    unawaited(_events?.cancel());
    _disposed = true;
    super.dispose();
  }
}
