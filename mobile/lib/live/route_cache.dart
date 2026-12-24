import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../auth/account_data.dart';

/// A ride and its route as this phone last loaded them, shown when Groupify cannot be reached (ADR-081).
@immutable
class OfflineRide {
  const OfflineRide({required this.savedAt, required this.role, required this.ride, required this.route});

  /// When the copy was saved; the screens say how old it is.
  final DateTime savedAt;
  final CommunityRole role;
  final Ride ride;
  final RoutePlan route;
}

/// Where the copies are kept: rows of text under a key.
abstract class RouteRows {
  /// Every row whose key starts with [prefix].
  Future<Map<String, String>> withPrefix(String prefix);
  Future<void> put(String key, String value);
  Future<void> remove(String key);
}

/// Encrypted rows on phones, in the same store as the account's other rows (Android Keystore, iOS Keychain on this
/// device only), so a closed account or a revoked session removes them with the rest ([clearAccountData]).
class SecureRouteRows implements RouteRows {
  SecureRouteRows([this._storage = accountDataStorage]);
  final FlutterSecureStorage _storage;

  @override
  Future<Map<String, String>> withPrefix(String prefix) async =>
      Map.fromEntries((await _storage.readAll()).entries.where((entry) => entry.key.startsWith(prefix)));

  @override
  Future<void> put(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> remove(String key) => _storage.delete(key: key);
}

/// Rows kept only while the app runs: the web app, which cannot keep them encrypted, and tests.
class MemoryRouteRows implements RouteRows {
  final rows = <String, String>{};

  @override
  Future<Map<String, String>> withPrefix(String prefix) async =>
      Map.fromEntries(rows.entries.where((entry) => entry.key.startsWith(prefix)));

  @override
  Future<void> put(String key, String value) async => rows[key] = value;

  @override
  Future<void> remove(String key) async => rows.remove(key);
}

/// Copies of the rides a rider opened that have not finished, with their routes (ADR-081). Ride Details and the live ride
/// keep the last ride and route they loaded, and show them when Groupify cannot be reached, so a rider in an area without
/// signal still has the stops and the road. A copy is removed once the ride is seen finished, after 30 days, or when more
/// than 20 are kept (oldest first). Failures to read or write a copy never stop a screen from loading.
class RouteCache {
  RouteCache(this._rows, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final RouteRows _rows;
  final DateTime Function() _clock;

  static final _web = RouteCache(MemoryRouteRows());

  /// Encrypted storage on phones; in memory, for the open page only, on the web.
  static RouteCache platform() => kIsWeb ? _web : RouteCache(SecureRouteRows());

  static const maxAge = Duration(days: 30);
  static const maxRides = 20;

  static String _prefix(String account) => 'groupify.route.v1.$account.';
  static String _key(String account, String rideId) => '${_prefix(account)}$rideId';

  /// Keeps [ride] and [route], the server's answers for one ride, for [account]. A finished ride is forgotten instead.
  Future<void> keep(String account, String communityId, String rideId, {required Map<String, dynamic> ride,
      required Map<String, dynamic> route}) async {
    try {
      if (ApiClient.parseRide(ride).ride.state == RideState.completed) {
        await _rows.remove(_key(account, rideId));
        return;
      }
      await _rows.put(_key(account, rideId), jsonEncode({'savedAt': _clock().toUtc().toIso8601String(), 'communityId': communityId,
        'ride': ride, 'route': route}));
      await _prune(account);
    } catch (_) {
      // A copy that cannot be saved only means no offline copy.
    }
  }

  /// The copy of [rideId] in [communityId] for [account], or null when there is none, it is too old or cannot be read.
  Future<OfflineRide?> read(String account, String communityId, String rideId) async {
    try {
      final key = _key(account, rideId);
      final raw = (await _rows.withPrefix(key))[key];
      if (raw == null) return null;
      final copy = _parse(raw);
      if (copy == null || copy.communityId != communityId || _clock().difference(copy.savedAt) > maxAge) {
        await _rows.remove(key);
        return null;
      }
      return copy.ride;
    } catch (_) {
      return null;
    }
  }

  /// Forgets the copy of [rideId], such as when the ride is seen finished.
  Future<void> forget(String account, String rideId) async {
    try {
      await _rows.remove(_key(account, rideId));
    } catch (_) {}
  }

  ({String communityId, DateTime savedAt, OfflineRide ride})? _parse(String raw) {
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.parse(json['savedAt'] as String);
      final ride = ApiClient.parseRide(json['ride'] as Map<String, dynamic>);
      return (communityId: json['communityId'] as String, savedAt: savedAt, ride: OfflineRide(savedAt: savedAt.toLocal(),
        role: ride.role, ride: ride.ride, route: RoutePlan.fromJson(json['route'] as Map<String, dynamic>)));
    } catch (_) {
      return null;
    }
  }

  /// Removes copies older than [maxAge], copies that cannot be read, and the oldest beyond [maxRides].
  Future<void> _prune(String account) async {
    final rows = await _rows.withPrefix(_prefix(account));
    final kept = <(String, DateTime)>[];
    for (final MapEntry(:key, :value) in rows.entries) {
      final copy = _parse(value);
      if (copy == null || _clock().difference(copy.savedAt) > maxAge) {
        await _rows.remove(key);
      } else {
        kept.add((key, copy.savedAt));
      }
    }
    kept.sort((a, b) => b.$2.compareTo(a.$2));
    for (final (key, _) in kept.skip(maxRides)) {
      await _rows.remove(key);
    }
  }
}
