import 'package:flutter/foundation.dart';

/// API origin of the existing Groupify backend. Pass it at build time:
///   flutter run --dart-define=GROUPIFY_API_URL=http://127.0.0.1:3000
/// Debug builds default to the local backend on loopback (Android: run `adb reverse tcp:3000 tcp:3000`).
/// Release builds have no default and must use a trusted HTTPS origin.
const _configured = String.fromEnvironment('GROUPIFY_API_URL');

String get apiBaseUrl {
  final value = _configured.isNotEmpty ? _configured : (kReleaseMode ? '' : 'http://127.0.0.1:3000');
  return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}
