import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A location captured on this phone that the server has not acknowledged yet. The sample id is the server's idempotency
/// key, so sending it again after an unclear answer cannot store a second copy.
@immutable
class QueuedPoint {
  const QueuedPoint({required this.sampleId, required this.capturedAt, required this.latitude, required this.longitude,
    required this.accuracyM});
  final String sampleId;
  final DateTime capturedAt;
  final double latitude;
  final double longitude;
  final double accuracyM;

  Map<String, Object> toJson() => {'sampleId': sampleId, 'capturedAt': capturedAt.toUtc().toIso8601String(),
    'latitude': latitude, 'longitude': longitude, 'accuracyM': accuracyM};

  static QueuedPoint? fromJson(Object? json) {
    if (json is! Map || json.length != 5) return null;
    final id = json['sampleId'], at = json['capturedAt'], lat = json['latitude'], lon = json['longitude'], acc = json['accuracyM'];
    if (id is! String || !RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(id) ||
        at is! String || lat is! num || lon is! num || acc is! num) {
      return null;
    }
    final captured = DateTime.tryParse(at);
    if (captured == null || !captured.isUtc) return null;
    return QueuedPoint(sampleId: id, capturedAt: captured, latitude: lat.toDouble(), longitude: lon.toDouble(),
      accuracyM: acc.toDouble());
  }
}

/// Keeps the points of one rider on one ride until the server acknowledges them
/// ([ADR-034](../../../docs/01-architecture/architecture-decisions/ADR-034-encrypted-foreground-location-queue.md)). A
/// point is saved before it is sent and removed once the server stored it.
abstract class LocationQueue {
  /// Whether saved points survive the app being closed.
  bool get persistent;

  /// The saved points of [scope], oldest first.
  Future<List<QueuedPoint>> read(String scope);

  /// Replaces the saved points of [scope]; an empty list removes them.
  Future<void> write(String scope, List<QueuedPoint> points);

  /// At most this many points wait for one ride. Sharing stops rather than drop a point.
  static const maxPoints = 2000;

  /// Points older than this are not kept: the server refuses them, and this bounds what an interrupted session leaves.
  static const maxAge = Duration(days: 30);

  /// Encrypted storage on phones: Android Keystore keys, and the iOS Keychain on this device only. A browser cannot keep
  /// it encrypted, so on the web the points stay in memory only, while the live screen is open.
  static LocationQueue platform() => kIsWeb ? MemoryLocationQueue() : SecureLocationQueue();
}

class SecureLocationQueue implements LocationQueue {
  SecureLocationQueue({FlutterSecureStorage? storage, DateTime Function()? clock})
      : _storage = storage ?? const FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device)),
        _clock = clock ?? DateTime.now;
  final FlutterSecureStorage _storage;
  final DateTime Function() _clock;

  @override
  bool get persistent => true;

  /// The scope starts with the signed-in account id, so deactivating the account or finding its session revoked removes
  /// these rows with the rest of that account's data on the phone.
  String _key(String scope) => 'groupify.location.v1.$scope';

  @override
  Future<List<QueuedPoint>> read(String scope) async {
    final raw = await _storage.read(key: _key(scope));
    if (raw == null) return const [];
    final points = <QueuedPoint>[];
    var dropped = false;
    try {
      final list = jsonDecode(raw);
      if (list is! List) throw const FormatException('points');
      final oldest = _clock().toUtc().subtract(LocationQueue.maxAge);
      for (final item in list) {
        final point = QueuedPoint.fromJson(item);
        if (point == null) throw const FormatException('point');
        if (point.capturedAt.isBefore(oldest)) {
          dropped = true;
        } else {
          points.add(point);
        }
      }
    } on FormatException {
      // Rows this version cannot read cannot be sent again safely, so they are removed rather than guessed at.
      await _storage.delete(key: _key(scope));
      return const [];
    }
    if (dropped) await write(scope, points);
    return points;
  }

  @override
  Future<void> write(String scope, List<QueuedPoint> points) => points.isEmpty
      ? _storage.delete(key: _key(scope))
      : _storage.write(key: _key(scope), value: jsonEncode([for (final point in points) point.toJson()]));
}

/// Keeps points only while the app runs. Nothing is written to disk.
class MemoryLocationQueue implements LocationQueue {
  final _rows = <String, List<QueuedPoint>>{};

  @override
  bool get persistent => false;

  @override
  Future<List<QueuedPoint>> read(String scope) async => List.of(_rows[scope] ?? const []);

  @override
  Future<void> write(String scope, List<QueuedPoint> points) async {
    if (points.isEmpty) {
      _rows.remove(scope);
    } else {
      _rows[scope] = List.of(points);
    }
  }
}
