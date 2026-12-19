import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../auth/account_data.dart';
import 'models.dart';

/// Remembers, on this phone only, the time of the newest activity the rider has seen in the Activity list, so Home's bell
/// can show that something new arrived since (ADR-082). Nothing is sent to the server: it is not a read receipt.
///
/// The row is kept per account in [accountDataStorage], so it goes with the account's other rows on deactivation, a
/// deletion request or a revoked session.
class ActivitySeen {
  ActivitySeen(this.accountId, [FlutterSecureStorage? storage]) : _storage = storage ?? accountDataStorage;
  final String accountId;
  final FlutterSecureStorage _storage;

  String get _key => 'groupify.activity.v1.$accountId.seen';

  /// Null when the rider has never opened the Activity list on this phone, or the row cannot be read.
  Future<DateTime?> read() async {
    try {
      final value = await _storage.read(key: _key);
      return value == null ? null : DateTime.tryParse(value);
    } catch (_) {
      return null;
    }
  }

  /// Records that the rider has seen everything up to [newest]. It never moves back, so an older page cannot undo it.
  Future<void> markSeen(DateTime newest) async {
    try {
      final seen = await read();
      if (seen != null && !newest.isAfter(seen)) return;
      await _storage.write(key: _key, value: newest.toUtc().toIso8601String());
    } catch (_) {
      // The bell may show the dot again; nothing else depends on this row.
    }
  }
}

/// Whether [items] hold something the rider has not seen: newer than [seen] and not done by the rider themselves.
bool hasNewActivity(Iterable<ActivityItem> items, DateTime? seen) =>
    items.any((item) => !item.mine && (seen == null || item.occurredAt.isAfter(seen)));
