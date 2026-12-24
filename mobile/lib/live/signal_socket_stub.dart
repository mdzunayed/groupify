import 'ride_signals.dart';

/// Browsers cannot send the Authorization header on a WebSocket, so the web build has no ride events socket.
SignalSocketConnector? get connectSignalSocket => null;
