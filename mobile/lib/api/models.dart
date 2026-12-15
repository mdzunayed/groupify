/// Data shapes returned by the Groupify backend (see docs/03-api/openapi.json).
library;

class Account {
  Account({required this.accountId, required this.username, required this.displayName});
  final String accountId;
  final String username;
  final String displayName;

  static Account? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['accountId'], user = json['username'], name = json['displayName'];
    if (id is! String || user is! String || name is! String) return null;
    return Account(accountId: id, username: user, displayName: name);
  }
}

enum CommunityRole { leader, coLeader, member }

CommunityRole parseRole(Object? value) => switch (value) {
  'Leader' => CommunityRole.leader,
  'Co-leader' => CommunityRole.coLeader,
  'Member' => CommunityRole.member,
  _ => throw const FormatException('role'),
};

extension CommunityRoleLabel on CommunityRole {
  String get label => switch (this) {
    CommunityRole.leader => 'Leader',
    CommunityRole.coLeader => 'Co-leader',
    CommunityRole.member => 'Member',
  };
  bool get canManage => this != CommunityRole.member;
}

class Community {
  Community({required this.id, required this.name, required this.role});
  final String id;
  final String name;
  final CommunityRole role;

  factory Community.fromJson(Map<String, dynamic> json) =>
      Community(id: json['id'] as String, name: json['name'] as String, role: parseRole(json['role']));
}

enum RideState { draft, active, completed }

class Ride {
  Ride({required this.id, required this.communityId, required this.scheduled, required this.scheduledFor, this.name, this.vehicleType,
    required this.state, required this.createdAt, required this.startedAt, required this.endedAt, required this.joined});
  final String id;
  final String communityId;
  final bool scheduled;
  final DateTime? scheduledFor;

  /// The title the leader gave the ride, or null for rides created without one.
  final String? name;
  final RiderType? vehicleType;
  final RideState state;
  final DateTime createdAt;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final bool joined;

  factory Ride.fromJson(Map<String, dynamic> json) {
    DateTime? time(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();
    return Ride(
      id: json['id'] as String,
      communityId: json['communityId'] as String,
      scheduled: json['mode'] == 'scheduled',
      scheduledFor: time(json['scheduledFor']),
      name: json['title'] as String?,
      vehicleType: parseVehicleType(json['vehicleType']),
      state: switch (json['state']) { 'draft' => RideState.draft, 'active' => RideState.active, 'completed' => RideState.completed,
        _ => throw const FormatException('state') },
      createdAt: time(json['createdAt'])!,
      startedAt: time(json['startedAt']),
      endedAt: time(json['endedAt']),
      joined: json['joined'] as bool,
    );
  }

  /// The leader's title; rides created before titles existed describe themselves instead.
  String get title => name ?? (state == RideState.active ? 'Live ride' : scheduled ? 'Scheduled ride' : 'Immediate ride');

  /// The instant the ride is about: when it started, else when it is planned, else when it was created.
  DateTime get instant => startedAt ?? scheduledFor ?? createdAt;
}

class RideHistoryEntry {
  RideHistoryEntry({required this.ride, required this.durationSeconds, required this.breakpointCount});
  final Ride ride;
  final int durationSeconds;
  final int breakpointCount;

  factory RideHistoryEntry.fromJson(Map<String, dynamic> json) => RideHistoryEntry(
    ride: Ride.fromJson(json['ride'] as Map<String, dynamic>),
    durationSeconds: json['durationSeconds'] as int,
    breakpointCount: json['breakpointCount'] as int,
  );
}

class RideStatistics {
  RideStatistics({required this.completedRides, required this.totalDurationSeconds});
  final int completedRides;
  final int totalDurationSeconds;
}

enum RiderType {
  motorcycle('Motorcycle'),
  bicycle('Bicycle');

  const RiderType(this.label);
  final String label;
}

RiderType? parseVehicleType(Object? value) => switch (value) {
  null => null,
  'motorcycle' => RiderType.motorcycle,
  'bicycle' => RiderType.bicycle,
  _ => throw const FormatException('vehicleType'),
};

class Profile {
  Profile({required this.displayName, required this.riderType, required this.vehicleDescription, required this.etag});
  final String displayName;
  final RiderType riderType;
  final String? vehicleDescription;
  final String etag;
}

class Page<T> {
  Page(this.items, this.nextCursor);
  final List<T> items;
  final String? nextCursor;
}

class RidePoint {
  const RidePoint(this.latitude, this.longitude);
  final double latitude;
  final double longitude;

  factory RidePoint.fromJson(Map<String, dynamic> json) =>
      RidePoint((json['latitude'] as num).toDouble(), (json['longitude'] as num).toDouble());
}

/// The saved route: an ordered list of breakpoints and an optional destination. No start point and no road geometry.
class RoutePlan {
  RoutePlan({required this.revision, required this.destination, required this.breakpoints});
  final int revision;
  final RidePoint? destination;
  final List<RidePoint> breakpoints;

  factory RoutePlan.fromJson(Map<String, dynamic> json) => RoutePlan(
    revision: json['revision'] as int,
    destination: json['destination'] == null ? null : RidePoint.fromJson(json['destination'] as Map<String, dynamic>),
    breakpoints: (json['breakpoints'] as List).map((e) => RidePoint.fromJson(e as Map<String, dynamic>)).toList(),
  );

  /// Breakpoints in order, then the destination.
  List<RidePoint> get stops => [...breakpoints, ?destination];
  bool get isEmpty => destination == null && breakpoints.isEmpty;
}

class EmergencyRecord {
  EmergencyRecord({required this.id, required this.triggeredAt, required this.resolvedAt});
  final String id;
  final DateTime triggeredAt;
  final DateTime? resolvedAt;

  factory EmergencyRecord.fromJson(Map<String, dynamic> json) => EmergencyRecord(
    id: json['id'] as String,
    triggeredAt: DateTime.parse(json['triggeredAt'] as String).toLocal(),
    resolvedAt: json['resolvedAt'] == null ? null : DateTime.parse(json['resolvedAt'] as String).toLocal(),
  );
}
