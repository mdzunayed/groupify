import 'api_client.dart';
import 'models.dart';

export 'models.dart' show CommunityHistory, CommunityRide;

/// Everything the tab screens show, read from the rider's own ride lists across all their communities (ADR-080).
class RiderOverview {
  RiderOverview({required this.communities, required this.moreCommunities, required this.rides, required this.history,
    this.ridesCursor, this.historyCursor, this.completedRides, this.measuredRides, this.distanceMeters});
  final List<Community> communities;

  /// True when the rider belongs to more communities than the first page lists.
  final bool moreCommunities;

  /// Live rides first, then planned rides soonest first, as the server orders them.
  final List<CommunityRide> rides;
  final List<CommunityHistory> history;

  /// Where the next page of [rides] or [history] starts; null when there is no more.
  final String? ridesCursor;
  final String? historyCursor;

  /// Finished rides the rider joined; null when statistics were not asked for.
  final int? completedRides;

  /// Completed rides with a recorded distance, and that distance in metres (ADR-077); null like [completedRides].
  final int? measuredRides;
  final int? distanceMeters;

  /// Live and planned rides, in the server's order.
  List<CommunityRide> get upcoming => rides;

  /// This overview with the next page of rides added. A ride already shown is not repeated: one that started or ended
  /// between pages can come again.
  RiderOverview withMoreRides(Page<CommunityRide> page) {
    final shown = {for (final r in rides) r.ride.id};
    return _copy(rides: [...rides, ...page.items.where((r) => shown.add(r.ride.id))], ridesCursor: page.nextCursor);
  }

  /// This overview with the next page of finished rides added.
  RiderOverview withMoreHistory(Page<CommunityHistory> page) {
    final shown = {for (final h in history) h.entry.ride.id};
    return _copy(history: [...history, ...page.items.where((h) => shown.add(h.entry.ride.id))], historyCursor: page.nextCursor);
  }

  RiderOverview _copy({List<CommunityRide>? rides, String? ridesCursor, List<CommunityHistory>? history, String? historyCursor}) =>
    RiderOverview(communities: communities, moreCommunities: moreCommunities, rides: rides ?? this.rides,
      history: history ?? this.history, ridesCursor: rides == null ? this.ridesCursor : ridesCursor,
      historyCursor: history == null ? this.historyCursor : historyCursor, completedRides: completedRides,
      measuredRides: measuredRides, distanceMeters: distanceMeters);
}

/// Reads the rider's communities and their rides across all of them, in a few requests whatever the number of
/// communities. Any failure fails the whole read, so a screen never shows part of the rides as if it were all of them.
Future<RiderOverview> loadOverview(ApiClient api, {bool history = false, bool statistics = false}) async {
  await api.bootstrap();
  final communities = api.communities();
  final rides = api.myRides();
  final past = history ? api.myHistory() : null;
  final stats = statistics ? api.myStatistics() : null;
  // Wait for all of them, so a failure does not leave the others unobserved.
  await Future.wait<Object?>([communities, rides, ?past, ?stats]);
  final page = await communities, ridePage = await rides, pastPage = await past, totals = await stats;
  return RiderOverview(
    communities: page.items,
    moreCommunities: page.nextCursor != null,
    rides: ridePage.items,
    ridesCursor: ridePage.nextCursor,
    history: pastPage?.items ?? const [],
    historyCursor: pastPage?.nextCursor,
    completedRides: totals?.completedRides,
    measuredRides: totals?.measuredRides,
    distanceMeters: totals?.totalDistanceMeters,
  );
}
