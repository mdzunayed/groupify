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
  const RidePoint(this.latitude, this.longitude, {this.name});
  final double latitude;
  final double longitude;

  /// A route stop's place name, such as "Riverside Cafe", when the leader picked a place or named the stop. Rider and
  /// SOS positions have none.
  final String? name;

  factory RidePoint.fromJson(Map<String, dynamic> json) =>
      RidePoint((json['latitude'] as num).toDouble(), (json['longitude'] as num).toDouble(), name: json['name'] as String?);

  /// The same place with [name] instead, or without a name when it is null.
  RidePoint named(String? name) => RidePoint(latitude, longitude, name: name);
}

/// The saved route: an ordered list of breakpoints and an optional destination, each stop with an optional name. No start
/// point and no road geometry.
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

/// How the viewer relates to an SOS: they sent it, they were on the ride when it was sent, or they joined later.
enum EmergencyRelation { trigger, recipient, other }

/// The sender's last shared point that the server attached to an SOS when it was recorded. It is not a live position.
class EmergencyLocation {
  EmergencyLocation({required this.point, required this.accuracyM, required this.capturedAt});
  final RidePoint point;
  final double accuracyM;
  final DateTime capturedAt;
}

/// An SOS on a ride. The active status read adds [relation] and [location]; activation receipts and history have
/// neither.
class EmergencyRecord {
  EmergencyRecord({required this.id, required this.rideId, required this.triggeredBy, required this.triggeredAt,
    required this.resolvedAt, this.resolvedBy, this.relation, this.location});
  final String id;
  final String rideId;
  final String triggeredBy;
  final DateTime triggeredAt;
  final DateTime? resolvedAt;
  final String? resolvedBy;
  final EmergencyRelation? relation;
  final EmergencyLocation? location;

  bool get resolved => resolvedAt != null;

  factory EmergencyRecord.fromJson(Map<String, dynamic> json) {
    final resolvedAt = json['resolvedAt'] == null ? null : DateTime.parse(json['resolvedAt'] as String).toLocal();
    final state = json['state'];
    if (state != (resolvedAt == null ? 'active' : 'resolved')) throw const FormatException('state');
    final location = json['location'] as Map<String, dynamic>?;
    return EmergencyRecord(
      id: json['id'] as String,
      rideId: json['rideId'] as String,
      triggeredBy: json['triggeredBy'] as String,
      triggeredAt: DateTime.parse(json['triggeredAt'] as String).toLocal(),
      resolvedAt: resolvedAt,
      resolvedBy: json['resolvedBy'] as String?,
      relation: switch (json['viewerRelation']) {
        null => null,
        'trigger' => EmergencyRelation.trigger,
        'recipient' => EmergencyRelation.recipient,
        'other' => EmergencyRelation.other,
        _ => throw const FormatException('viewerRelation'),
      },
      location: location == null ? null : EmergencyLocation(
        point: RidePoint((location['latitude'] as num).toDouble(), (location['longitude'] as num).toDouble()),
        accuracyM: (location['accuracyM'] as num).toDouble(),
        capturedAt: DateTime.parse(location['capturedAt'] as String).toLocal(),
      ),
    );
  }
}

/// For the rider who sent an SOS: how many riders it was meant for (the riders on the ride when it was sent) and how
/// many of their apps reported showing it. Neither number says a person read it.
class EmergencyReceipts {
  EmergencyReceipts({required this.intended, required this.acknowledged});
  final int intended;
  final int acknowledged;
}

/// The control session and fence that let this rider give the push-to-talk floor back.
class FloorControl {
  const FloorControl({required this.sessionId, required this.fence});
  final String sessionId;

  /// The slot generation as the decimal string the server sent; it is never parsed into a number.
  final String fence;

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  static final _fence = RegExp(r'^[1-9][0-9]{0,18}$');

  factory FloorControl.fromJson(Map<String, dynamic> json) {
    final sessionId = (json['sessionId'] as String).toLowerCase(), fence = json['fence'] as String;
    if (json.length != 2 || !_uuid.hasMatch(sessionId) || !_fence.hasMatch(fence)) throw const FormatException('control');
    return FloorControl(sessionId: sessionId, fence: fence);
  }

  @override
  bool operator ==(Object other) => other is FloorControl && other.sessionId == sessionId && other.fence == fence;

  @override
  int get hashCode => Object.hash(sessionId, fence);
}

/// Who holds a ride's push-to-talk floor. This is floor control only: no audio is carried yet, so holding the floor does
/// not mean anyone hears the holder. [control] is present only when the holder is this rider's own account.
class FloorHolder {
  FloorHolder({required this.accountId, required this.role, required this.claimedAt, this.control});
  final String accountId;
  final CommunityRole role;
  final DateTime claimedAt;
  final FloorControl? control;

  bool get mine => control != null;

  factory FloorHolder.fromJson(Map<String, dynamic> json) {
    final control = json['control'];
    return FloorHolder(
      accountId: json['accountId'] as String,
      role: parseRole(json['role']),
      claimedAt: DateTime.parse(json['claimedAt'] as String).toLocal(),
      control: control == null ? null : FloorControl.fromJson(control as Map<String, dynamic>),
    );
  }
}

/// A rider's recent position on an active ride. The API exposes no name, only the account id.
class RiderLocation {
  RiderLocation({required this.accountId, required this.point, required this.accuracyM, required this.capturedAt, required this.receivedAt});
  final String accountId;
  final RidePoint point;
  final double accuracyM;
  final DateTime capturedAt;
  final DateTime receivedAt;

  factory RiderLocation.fromJson(Map<String, dynamic> json) => RiderLocation(
    accountId: json['accountId'] as String,
    point: RidePoint((json['latitude'] as num).toDouble(), (json['longitude'] as num).toDouble()),
    accuracyM: (json['accuracyM'] as num).toDouble(),
    capturedAt: DateTime.parse(json['capturedAt'] as String).toLocal(),
    receivedAt: DateTime.parse(json['receivedAt'] as String).toLocal(),
  );
}

enum ChatRelation { sender, recipient, other }

class ChatMessage {
  ChatMessage({required this.id, required this.sequence, required this.senderAccountId, required this.announcement,
    required this.relation, required this.body, required this.createdAt});
  final String id;
  final BigInt sequence;
  final String senderAccountId;
  final bool announcement;
  final ChatRelation relation;
  final String body;
  final DateTime createdAt;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as String,
    sequence: BigInt.parse(json['sequence'] as String),
    senderAccountId: json['senderAccountId'] as String,
    announcement: switch (json['kind']) { 'text' => false, 'announcement' => true, _ => throw const FormatException('kind') },
    relation: switch (json['viewerRelation']) {
      'sender' => ChatRelation.sender, 'recipient' => ChatRelation.recipient, 'other' => ChatRelation.other,
      _ => throw const FormatException('viewerRelation') },
    body: json['body'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
  );
}

/// Acknowledgement counts for a message the rider sent. They count app acknowledgements, not people who read it.
class ChatReceipts {
  ChatReceipts({required this.intended, required this.delivered, required this.read});
  final int intended;
  final int delivered;
  final int read;
}

/// A short, stable label for a rider the API identifies only by account id, e.g. "Rider ·3f2a".
String riderLabel(String accountId) {
  final compact = accountId.replaceAll('-', '');
  return 'Rider ·${compact.length <= 4 ? compact : compact.substring(compact.length - 4)}';
}
