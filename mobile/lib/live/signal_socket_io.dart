import 'dart:io';

import 'ride_signals.dart';

/// Phones open the ride events socket with dart:io, which sends the bearer token in the Authorization header and answers
/// the server's pings.
SignalSocketConnector? get connectSignalSocket => _connect;

Future<SignalSocket> _connect(Uri url, String token) async {
  final socket = await WebSocket.connect(url.toString(), headers: {'Authorization': 'Bearer $token'})
      .timeout(const Duration(seconds: 15));
  socket.pingInterval = const Duration(seconds: 30);
  return _IoSignalSocket(socket);
}

class _IoSignalSocket implements SignalSocket {
  _IoSignalSocket(this._socket);
  final WebSocket _socket;

  @override
  Stream<dynamic> get messages => _socket;

  @override
  void send(String text) {
    if (_socket.readyState == WebSocket.open) _socket.add(text);
  }

  @override
  Future<void> close() => _socket.close();
}
