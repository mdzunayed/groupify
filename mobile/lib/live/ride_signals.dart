import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import '../config.dart';
import 'signal_socket_stub.dart' if (dart.library.io) 'signal_socket_io.dart' as platform;

/// What changed on a ride, as the backend's ride events socket says it (ADR-082). A topic is only a hint: the screen
/// refetches over HTTP, where every read checks the rider's access.
enum RideTopic { chat, locations, sos, speaker, ride }

/// Hints that something changed on a ride, so screens refresh at once instead of waiting for their next poll.
abstract class RideSignalFeed {
  /// Hints for the ride. Listening follows the ride; cancelling the last listener stops following it. When the ride is
  /// followed again after a gap (a new connection), every topic is hinted once, since changes may have been missed.
  Stream<Set<RideTopic>> topics(String communityId, String rideId);

  /// Whether hints for [rideId] are arriving now. While they are, screens may poll much less often.
  bool isLive(String rideId);
}

/// One socket connection to the ride events socket.
abstract class SignalSocket {
  Stream<dynamic> get messages;
  void send(String text);
  Future<void> close();
}

/// Opens a socket to [url] with the bearer [token] in the Authorization header. Throws when it cannot.
typedef SignalSocketConnector = Future<SignalSocket> Function(Uri url, String token);

/// The ride events socket for the signed-in session. It connects only while some screen follows a ride, reconnects
/// with a growing delay when the connection drops, and is closed on sign out. Browsers cannot send the Authorization
/// header on a WebSocket, so on the web it never connects and screens keep polling.
class RideSignals implements RideSignalFeed {
  RideSignals({required this.tokenProvider, SignalSocketConnector? connector, String? baseUrl})
      : _connector = connector ?? platform.connectSignalSocket,
        _url = eventsUrl(baseUrl ?? apiBaseUrl);

  final String? Function() tokenProvider;
  final SignalSocketConnector? _connector;
  final Uri? _url;

  /// The `/v1/events` address for an API origin, or null when it has none.
  static Uri? eventsUrl(String base) {
    if (base.isEmpty) return null;
    final uri = Uri.tryParse(base);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return null;
    return uri.replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws', path: '${uri.path}/v1/events');
  }

  final Map<String, _Follow> _rides = {};
  SignalSocket? _socket;
  StreamSubscription<dynamic>? _listening;
  Timer? _retry;
  int _failures = 0;
  bool _connecting = false;
  bool _closed = false;

  /// Whether this build can use the socket at all.
  bool get available => _connector != null && _url != null;

  @override
  Stream<Set<RideTopic>> topics(String communityId, String rideId) {
    final id = rideId.toLowerCase();
    late final StreamController<Set<RideTopic>> controller;
    controller = StreamController<Set<RideTopic>>(
      onListen: () => _add(communityId.toLowerCase(), id, controller),
      onCancel: () => _remove(id, controller),
    );
    return controller.stream;
  }

  @override
  bool isLive(String rideId) => _rides[rideId.toLowerCase()]?.live ?? false;

  void _add(String communityId, String rideId, StreamController<Set<RideTopic>> controller) {
    if (_closed) return;
    final follow = _rides.putIfAbsent(rideId, () => _Follow(communityId));
    follow.listeners.add(controller);
    if (follow.listeners.length == 1) {
      if (_socket != null) _subscribe(rideId, follow);
      _connect();
    }
  }

  void _remove(String rideId, StreamController<Set<RideTopic>> controller) {
    final follow = _rides[rideId];
    if (follow == null) return;
    follow.listeners.remove(controller);
    if (follow.listeners.isNotEmpty) return;
    _rides.remove(rideId);
    _socket?.send(jsonEncode({'event': 'unsubscribe', 'rideId': rideId}));
    if (_rides.isEmpty) _disconnect();
  }

  Future<void> _connect() async {
    if (_closed || _connecting || _socket != null || _retry != null || _rides.isEmpty || !available) return;
    final token = tokenProvider();
    if (token == null || token.isEmpty) return;
    _connecting = true;
    SignalSocket? socket;
    try {
      socket = await _connector!(_url!, token);
    } catch (_) {
      socket = null;
    }
    _connecting = false;
    if (socket == null) { _scheduleRetry(); return; }
    if (_closed || _rides.isEmpty) { unawaited(socket.close()); return; }
    _socket = socket;
    _listening = socket.messages.listen(_message, onDone: _dropped, onError: (_) => _dropped(), cancelOnError: true);
    for (final entry in _rides.entries) {
      _subscribe(entry.key, entry.value);
    }
  }

  void _subscribe(String rideId, _Follow follow) {
    _socket?.send(jsonEncode({'event': 'subscribe', 'communityId': follow.communityId, 'rideId': rideId}));
  }

  void _message(dynamic data) {
    if (data is! String) return;
    Object? frame;
    try {
      frame = jsonDecode(data);
    } catch (_) {
      return;
    }
    if (frame is! Map || frame['data'] is! Map) return;
    final body = frame['data'] as Map;
    final rideId = body['rideId'];
    switch (frame['event']) {
      case 'connected':
        _failures = 0;
      case 'subscribed':
        final follow = rideId is String ? _rides[rideId] : null;
        if (follow == null) return;
        follow.live = true;
        // Whatever changed while this ride was not followed is fetched now.
        follow.deliver(RideTopic.values.toSet());
      case 'subscribe_failed' || 'unsubscribed':
        // Not following any more: the screens' own polling decides what the rider sees.
        final follow = rideId is String ? _rides[rideId] : null;
        follow?.live = false;
      case 'ride_changed':
        final follow = rideId is String ? _rides[rideId] : null;
        final names = body['topics'];
        if (follow == null || names is! List) return;
        final topics = {for (final topic in RideTopic.values) if (names.contains(topic.name)) topic};
        if (topics.isNotEmpty) follow.deliver(topics);
    }
  }

  void _dropped() {
    _listening = null;
    _socket = null;
    for (final follow in _rides.values) {
      follow.live = false;
    }
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_closed || _rides.isEmpty || _retry != null) return;
    _failures++;
    final seconds = math.min(60, 1 << math.min(_failures, 6));
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      unawaited(_connect());
    });
  }

  void _disconnect() {
    _retry?.cancel();
    _retry = null;
    unawaited(_listening?.cancel());
    _listening = null;
    final socket = _socket;
    _socket = null;
    _failures = 0;
    if (socket != null) unawaited(socket.close());
  }

  /// Closes the socket for good: called on sign out.
  void close() {
    _closed = true;
    _disconnect();
    for (final follow in _rides.values) {
      for (final listener in follow.listeners.toList()) {
        unawaited(listener.close());
      }
    }
    _rides.clear();
  }
}

class _Follow {
  _Follow(this.communityId);
  final String communityId;
  final Set<StreamController<Set<RideTopic>>> listeners = {};
  bool live = false;

  void deliver(Set<RideTopic> topics) {
    for (final listener in listeners.toList()) {
      if (!listener.isClosed) listener.add(topics);
    }
  }
}
