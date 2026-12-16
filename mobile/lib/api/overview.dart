import 'api_client.dart';
import 'models.dart';

class CommunityRide {
  CommunityRide(this.ride, this.community);
  final Ride ride;
  final Community community;
}

class CommunityHistory {
  CommunityHistory(this.entry, this.community);
  final RideHistoryEntry entry;
  final Community community;
}

/// Everything the tab screens show, read in one pass from the rider's communities.
class RiderOverview {
  RiderOverview({required this.communities, required this.moreCommunities, required this.rides, required this.history,
    required this.completedRides, required this.partial, this.measuredRides, this.distanceMeters});
  final List<Community> communities;
  final bool moreCommunities;
  final List<CommunityRide> rides;
  final List<CommunityHistory> history;
  /// Null when a community's statistics could not be read, so the total would be wrong.
  final int? completedRides;
  /// Completed rides with a recorded distance, and that distance in metres (ADR-077); null like [completedRides].
  final int? measuredRides;
  final int? distanceMeters;
  /// True when some communities could not be read: their rides are missing, not empty.
  final bool partial;

  /// Live rides first, then planned rides soonest first.
  List<CommunityRide> get upcoming {
    final live = rides.where((r) => r.ride.state == RideState.active).toList()..sort((a, b) => b.ride.instant.compareTo(a.ride.instant));
    final planned = rides.where((r) => r.ride.state == RideState.draft).toList()..sort((a, b) => a.ride.instant.compareTo(b.ride.instant));
    return [...live, ...planned];
  }
}

/// How many communities the tab screens read from; the rest are in Groups.
const communityLimit = 10;

Future<RiderOverview> loadOverview(ApiClient api, {bool history = false, bool statistics = false}) async {
  await api.bootstrap();
  final page = await api.communities();
  final selected = page.items.take(communityLimit).toList();
  final results = await Future.wait(selected.map((community) async {
    try {
      final rides = await api.rides(community.id);
      final past = history ? await api.history(community.id) : null;
      final stats = statistics ? await api.statistics(community.id) : null;
      return (community: community, rides: rides.rides.items, past: past?.items ?? const <RideHistoryEntry>[], stats: stats);
    } on ApiException catch (error) {
      if (error.kind == ApiFailure.authentication) rethrow;
      return null;
    }
  }));
  final settled = results.whereType<({Community community, List<Ride> rides, List<RideHistoryEntry> past, RideStatistics? stats})>().toList();
  final partial = settled.length != results.length;
  final past = [for (final r in settled) for (final e in r.past) CommunityHistory(e, r.community)]
    ..sort((a, b) => (b.entry.ride.endedAt ?? b.entry.ride.instant).compareTo(a.entry.ride.endedAt ?? a.entry.ride.instant));
  return RiderOverview(
    communities: page.items,
    moreCommunities: page.nextCursor != null || page.items.length > communityLimit,
    rides: [for (final r in settled) for (final ride in r.rides) CommunityRide(ride, r.community)],
    history: past,
    completedRides: statistics && !partial ? settled.fold<int>(0, (sum, r) => sum + (r.stats?.completedRides ?? 0)) : null,
    measuredRides: statistics && !partial ? settled.fold<int>(0, (sum, r) => sum + (r.stats?.measuredRides ?? 0)) : null,
    distanceMeters: statistics && !partial ? settled.fold<int>(0, (sum, r) => sum + (r.stats?.totalDistanceMeters ?? 0)) : null,
    partial: partial,
  );
}
