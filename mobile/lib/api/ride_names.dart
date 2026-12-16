import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'models.dart';

/// The names of a ride's riders, from its participant list (ADR-073). A rider learned once stays named while the app is
/// open, even after they leave the ride, so their earlier chat messages and SOS alerts keep their name. Anyone never seen
/// on the list keeps the short "Rider ·3f2a" label.
class RideNames extends ChangeNotifier {
  RideNames._();

  static final _byRide = <String, RideNames>{};

  /// The one directory for [rideId], shared by the live ride, chat and push-to-talk screens.
  factory RideNames.of(String rideId) => _byRide.putIfAbsent(rideId, RideNames._);

  /// Forgets every ride's names, on sign-out and in tests.
  static void clear() => _byRide.clear();

  final _members = <String, Member>{};
  RideRiders? _latest;
  Future<void>? _loading;

  /// The riders on the ride at the last refresh, or null before the first one.
  RideRiders? get latest => _latest;

  Member? member(String accountId) => _members[accountId];

  String name(String accountId) => _members[accountId]?.name ?? riderLabel(accountId);

  /// Loads the participant list again. Concurrent calls share one request; a failure keeps the names already known.
  Future<void> refresh(ApiClient api, String communityId, String rideId) => _loading ??= () async {
    try {
      final riders = await api.participants(communityId, rideId);
      for (final member in riders.participants) {
        _members[member.accountId] = member;
      }
      _latest = riders;
      notifyListeners();
    } on ApiException {
      // Names are a convenience; screens fall back to short labels.
    } finally {
      _loading = null;
    }
  }();
}
