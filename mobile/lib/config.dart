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

/// Optional raster map tiles for route planning, as an XYZ template such as https://tiles.example.com/{z}/{x}/{y}.png.
/// There is no default provider (ADR-005, ADR-029): without this define the planner draws a plain coordinate canvas
/// and makes no tile request. Only configure a provider whose terms, attribution and Bangladesh coverage were approved,
/// and never put a private key in it because the value ships inside the app.
const mapTileUrl = String.fromEnvironment('GROUPIFY_MAP_TILE_URL');

/// Attribution text the configured tile provider requires, shown on the map.
const mapAttribution = String.fromEnvironment('GROUPIFY_MAP_ATTRIBUTION');

/// Account deactivation, deletion requests and recovery. The backend serves these routes only on development and test
/// servers that set GROUPIFY_DEV_ACCOUNT_LIFECYCLE_ENABLED=true (deletion also needs GROUPIFY_DEV_ACCOUNT_ERASURE_ENABLED=true),
/// so the controls stay hidden unless the build passes --dart-define=GROUPIFY_DEV_ACCOUNT_LIFECYCLE=true.
const accountLifecycle = bool.fromEnvironment('GROUPIFY_DEV_ACCOUNT_LIFECYCLE');

bool get hasMapTiles => mapTileUrl.startsWith('https://') || (!kReleaseMode && mapTileUrl.startsWith('http://'));
