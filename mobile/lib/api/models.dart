/// Data shapes returned by the Groupify backend (see docs/03-api/openapi.json).
library;

import 'polyline.dart';

class Account {
  Account({required this.accountId, required this.username, required this.displayName, this.hasPassword = true, this.phone});
  final String accountId;
  final String username;
  final String displayName;

  /// False for an account made with a phone number: it signs in, closes and recovers with codes to [phone].
  final bool hasPassword;

  /// The verified phone number in international form, when the account has one.
  final String? phone;

  static Account? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['accountId'], user = json['username'], name = json['displayName'];
    final hasPassword = json['hasPassword'] ?? true, phone = json['phone'];
    if (id is! String || user is! String || name is! String || hasPassword is! bool || (phone != null && phone is! String)) return null;
    if (!hasPassword && phone == null) return null;
    return Account(accountId: id, username: user, displayName: name, hasPassword: hasPassword, phone: phone as String?);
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

/// Who can find and join a community (ADR-083). Public communities are listed on Discover and any rider may join them.
enum CommunityVisibility { private, public }

CommunityVisibility? parseVisibility(Object? value) => switch (value) {
  'private' => CommunityVisibility.private,
  'public' => CommunityVisibility.public,
  _ => null,
};

class Community {
  Community({required this.id, required this.name, required this.role, this.memberCount, this.description, this.visibility});
  final String id;
  final String name;
  final CommunityRole role;

  /// Members with active accounts, the caller included, as the community list gives it; null where the server sent none,
  /// such as right after creating a community.
  final int? memberCount;

  /// What the community is about, written by a Leader or Co-leader (ADR-075); null when there is none.
  final String? description;

  /// Null where the server sent none, such as a community named inside a ride or activity item.
  final CommunityVisibility? visibility;

  factory Community.fromJson(Map<String, dynamic> json) => Community(id: json['id'] as String, name: json['name'] as String,
    role: parseRole(json['role']), memberCount: (json['memberCount'] as num?)?.toInt(), description: json['description'] as String?,
    visibility: parseVisibility(json['visibility']));

  Community copyWith({CommunityRole? role, int? memberCount, CommunityVisibility? visibility}) => Community(id: id, name: name,
    role: role ?? this.role, memberCount: memberCount ?? this.memberCount, description: description, visibility: visibility ?? this.visibility);
}

/// A public community the rider is not in yet, as Discover lists it (ADR-083). Member names stay with its members.
class DiscoveredCommunity {
  DiscoveredCommunity({required this.id, required this.name, required this.memberCount, this.description});
  final String id;
  final String name;
  final int memberCount;
  final String? description;

  factory DiscoveredCommunity.fromJson(Map<String, dynamic> json) => DiscoveredCommunity(id: json['id'] as String,
    name: json['name'] as String, memberCount: (json['memberCount'] as num).toInt(), description: json['description'] as String?);
}

/// An invite code a Leader or Co-leader made (ADR-085): anyone who has it joins as a Member until [expiresAt].
class Invitation {
  Invitation({required this.code, required this.expiresAt});
  final String code;
  final DateTime expiresAt;

  factory Invitation.fromJson(Map<String, dynamic> json) =>
      Invitation(code: json['code'] as String, expiresAt: DateTime.parse(json['expiresAt'] as String).toLocal());
}

/// The community an invite code joins, shown before the rider joins it.
class InvitedCommunity {
  InvitedCommunity({required this.communityId, required this.name, required this.memberCount, required this.expiresAt,
    required this.joined, this.description});
  final String communityId;
  final String name;
  final String? description;
  final int memberCount;
  final DateTime expiresAt;

  /// Whether the rider is already a member.
  final bool joined;

  factory InvitedCommunity.fromJson(Map<String, dynamic> json) => InvitedCommunity(communityId: json['communityId'] as String,
    name: json['name'] as String, description: json['description'] as String?, memberCount: (json['memberCount'] as num).toInt(),
    expiresAt: DateTime.parse(json['expiresAt'] as String).toLocal(), joined: json['joined'] as bool);
}

/// A community member as the other members see them (ADR-073): the name and picture from the rider's own profile.
class Member {
  Member({required this.accountId, required this.displayName, required this.role, this.photoDigest});
  final String accountId;

  /// Null when the rider has not saved their rider details yet.
  final String? displayName;
  final CommunityRole role;

  /// Changes whenever the picture changes; null when there is no picture.
  final String? photoDigest;

  /// The rider's own name, or a short stable label when they have not set one.
  String get name => displayName ?? riderLabel(accountId);

  factory Member.fromJson(Map<String, dynamic> json) => Member(accountId: json['accountId'] as String,
    displayName: json['displayName'] as String?, role: parseRole(json['role']), photoDigest: json['photoDigest'] as String?);
}

/// A community announcement (ADR-081): a Leader or Co-leader posts it and every member reads it.
class Announcement {
  Announcement({required this.id, required this.title, required this.body, required this.createdAt, required this.authorAccountId,
    this.authorName, this.authorRole});
  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final String authorAccountId;

  /// The author's own name; null when they have no profile or are no longer a member.
  final String? authorName;

  /// The author's current role; null when they are no longer a member.
  final CommunityRole? authorRole;

  /// "Rahim · Leader", "Co-leader" without a name, or "Former member".
  String get byline => authorRole == null ? 'Former member' : [?authorName, authorRole!.label].join(' · ');

  factory Announcement.fromJson(Map<String, dynamic> json) {
    final author = json['author'] as Map<String, dynamic>;
    return Announcement(id: json['id'] as String, title: json['title'] as String, body: json['body'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String).toLocal(), authorAccountId: author['accountId'] as String,
      authorName: author['displayName'] as String?, authorRole: author['role'] == null ? null : parseRole(author['role']));
  }
}

enum ActivityKind { rideCreated, rideStarted, rideEnded, announcement }

/// One thing that happened in one of the rider's communities (ADR-082): a ride planned, started or ended, or an
/// announcement posted.
class ActivityItem {
  ActivityItem({required this.id, required this.kind, required this.occurredAt, required this.community, this.rideId,
    this.rideTitle, this.announcementId, this.announcementTitle, this.mine = false});
  final String id;
  final ActivityKind kind;
  final DateTime occurredAt;
  final Community community;

  /// The ride, for a ride item; its title is null when the ride was planned without one.
  final String? rideId;
  final String? rideTitle;

  /// The announcement, for an announcement item.
  final String? announcementId;
  final String? announcementTitle;

  /// True when the rider did it themselves, so it is not news to them.
  final bool mine;

  /// The line under the community name, as in design 04 ("New ride planned: Hilltop Sunrise"). An untitled ride is
  /// described without inventing a name.
  String get text {
    final name = rideTitle?.trim();
    final named = name != null && name.isNotEmpty;
    return switch (kind) {
      ActivityKind.rideCreated => named ? 'New ride planned: $name' : 'New ride planned',
      ActivityKind.rideStarted => named ? 'Ride started: $name' : 'A ride started',
      ActivityKind.rideEnded => named ? 'Ride completed: $name' : 'A ride was completed',
      ActivityKind.announcement => 'Announcement: $announcementTitle',
    };
  }

  /// Null for a kind this version of the app does not know, which a newer server may send.
  static ActivityItem? fromJson(Map<String, dynamic> json) {
    final kind = switch (json['kind']) {
      'ride_created' => ActivityKind.rideCreated,
      'ride_started' => ActivityKind.rideStarted,
      'ride_ended' => ActivityKind.rideEnded,
      'announcement' => ActivityKind.announcement,
      _ => null,
    };
    if (kind == null) return null;
    final ride = json['ride'] as Map<String, dynamic>?, announcement = json['announcement'] as Map<String, dynamic>?;
    if ((kind == ActivityKind.announcement) != (announcement != null) || (ride == null) == (announcement == null)) {
      throw const FormatException('Activity item is inconsistent');
    }
    return ActivityItem(id: json['id'] as String, kind: kind, occurredAt: DateTime.parse(json['occurredAt'] as String).toLocal(),
      community: Community.fromJson(json['community'] as Map<String, dynamic>),
      rideId: ride?['id'] as String?, rideTitle: ride?['title'] as String?,
      announcementId: announcement?['id'] as String?, announcementTitle: announcement?['title'] as String?,
      mine: json['mine'] as bool? ?? false);
  }
}

/// The riders of one ride: an active ride lists the riders on it now, a finished ride everyone who joined it and is
/// still a member. [others] are counted in the ride's total but not named, such as riders who have left the community.
class RideRiders {
  RideRiders(this.participants, this.others, {this.plannedBy});
  final List<Member> participants;
  final int others;

  /// The member who planned the ride, shown as its Ride Leader (ADR-074); null once they are no longer a member.
  final Member? plannedBy;
}

enum RideState { draft, active, completed }

class Ride {
  Ride({required this.id, required this.communityId, required this.scheduled, required this.scheduledFor, this.name, this.vehicleType,
    required this.state, required this.createdAt, required this.startedAt, required this.endedAt, required this.joined,
    this.going = false, this.participantCount});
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

  /// Whether this rider said they are going to this planned ride (ADR-076). False once it has started.
  final bool going;

  /// Joined this live ride, or going to this planned one.
  bool get yours => joined || going;

  /// The riders on an active ride now, everyone who joined a completed one, or the members going to a planned one.
  /// Null where the server sent none.
  final int? participantCount;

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
      going: json['going'] as bool? ?? false,
      participantCount: (json['participantCount'] as num?)?.toInt(),
    );
  }

  /// The leader's title; rides created before titles existed describe themselves instead.
  String get title => name ?? (state == RideState.active ? 'Live ride' : scheduled ? 'Scheduled ride' : 'Immediate ride');

  /// The instant the ride is about: when it started, else when it is planned, else when it was created.
  DateTime get instant => startedAt ?? scheduledFor ?? createdAt;
}

class RideHistoryEntry {
  RideHistoryEntry({required this.ride, required this.durationSeconds, required this.breakpointCount, this.distanceMeters});
  final Ride ride;
  final int durationSeconds;
  final int breakpointCount;

  /// How far this rider went, measured from the points they shared as the ride ended (ADR-077); null when they shared
  /// none, or the server sent none.
  final int? distanceMeters;

  factory RideHistoryEntry.fromJson(Map<String, dynamic> json) => RideHistoryEntry(
    ride: Ride.fromJson(json['ride'] as Map<String, dynamic>),
    durationSeconds: json['durationSeconds'] as int,
    breakpointCount: json['breakpointCount'] as int,
    distanceMeters: json['distanceMeters'] as int?,
  );
}

/// A ride with the community it belongs to, as the rider's own ride lists give it (ADR-080).
class CommunityRide {
  CommunityRide(this.ride, this.community);
  final Ride ride;
  final Community community;
}

/// A finished ride the rider joined, with its community (ADR-080).
class CommunityHistory {
  CommunityHistory(this.entry, this.community);
  final RideHistoryEntry entry;
  final Community community;
}

class RideStatistics {
  RideStatistics({required this.completedRides, required this.totalDurationSeconds, this.measuredRides = 0,
    this.totalDistanceMeters = 0});
  final int completedRides;
  final int totalDurationSeconds;

  /// Completed rides with a recorded distance for this rider, and that distance in total.
  final int measuredRides;
  final int totalDistanceMeters;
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
  Profile({required this.displayName, required this.riderType, required this.vehicleDescription, required this.etag,
    this.memberSince});
  final String displayName;
  final RiderType riderType;
  final String? vehicleDescription;
  final String etag;

  /// The month the account was created (UTC; the day is always 1), or null when the server did not send one.
  final DateTime? memberSince;

  /// "2024-01" as the server sends it, or null for anything else.
  static DateTime? parseMonth(Object? value) {
    final match = value is String ? RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(value) : null;
    return match == null ? null : DateTime.utc(int.parse(match[1]!), int.parse(match[2]!));
  }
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

/// The saved route: an ordered list of breakpoints and an optional destination, each stop with an optional name, and the
/// road between the stops when the leader's phone found it. No start point.
class RoutePlan {
  RoutePlan({required this.revision, required this.destination, required this.breakpoints, this.road});
  final int revision;
  final RidePoint? destination;
  final List<RidePoint> breakpoints;

  /// The road between the stops, with one leg for each pair of consecutive stops, or null when the route was saved
  /// without one: the stops are then joined by straight lines.
  final RoadRoute? road;

  factory RoutePlan.fromJson(Map<String, dynamic> json) {
    final destination = json['destination'] == null ? null : RidePoint.fromJson(json['destination'] as Map<String, dynamic>);
    final breakpoints = (json['breakpoints'] as List).map((e) => RidePoint.fromJson(e as Map<String, dynamic>)).toList();
    return RoutePlan(revision: json['revision'] as int, destination: destination, breakpoints: breakpoints,
      road: RoadRoute.tryParse(json['road'], stops: breakpoints.length + (destination == null ? 0 : 1)));
  }

  /// Breakpoints in order, then the destination.
  List<RidePoint> get stops => [...breakpoints, ?destination];
  bool get isEmpty => destination == null && breakpoints.isEmpty;
}

/// A route the rider keeps to plan a later ride on (ADR-078): a name, the stops and the road between them. It is the
/// rider's own; nobody else sees it.
class SavedRoute {
  SavedRoute({required this.id, required this.name, required this.destination, required this.breakpoints, this.road, required this.createdAt});
  final String id;
  final String name;
  final RidePoint? destination;
  final List<RidePoint> breakpoints;
  final RoadRoute? road;
  final DateTime createdAt;

  factory SavedRoute.fromJson(Map<String, dynamic> json) {
    final destination = json['destination'] == null ? null : RidePoint.fromJson(json['destination'] as Map<String, dynamic>);
    final breakpoints = (json['breakpoints'] as List).map((e) => RidePoint.fromJson(e as Map<String, dynamic>)).toList();
    return SavedRoute(id: json['id'] as String, name: json['name'] as String, destination: destination, breakpoints: breakpoints,
      road: RoadRoute.tryParse(json['road'], stops: breakpoints.length + (destination == null ? 0 : 1)),
      createdAt: DateTime.parse(json['createdAt'] as String));
  }

  /// Breakpoints in order, then the destination.
  List<RidePoint> get stops => [...breakpoints, ?destination];
}

/// Which roads a road route follows: those for a motorcycle or for a bicycle, from the ride's type. A ride without a
/// type follows motorcycle roads.
enum RoadMode {
  motorcycle('a motorcycle'),
  bicycle('a bicycle');

  const RoadMode(this.label);

  /// "a motorcycle", as in "follows the road for a motorcycle".
  final String label;

  static RoadMode of(RiderType? type) => type == RiderType.bicycle ? bicycle : motorcycle;
}

/// The road between two consecutive stops: its length and its line from one stop towards the next.
class RoadLeg {
  const RoadLeg({required this.distanceMeters, required this.points});
  final int distanceMeters;

  /// At least two points. The line starts and ends on the road nearest each stop.
  final List<RidePoint> points;

  double get km => distanceMeters / 1000;
}

/// One step of Geoapify's directions: how long it runs, how long Geoapify expects it to take, and the instruction at its
/// start, such as "Turn left onto Mirpur Road" (OD-05, ADR-086).
class DirectionStep {
  const DirectionStep({required this.distanceMeters, required this.seconds, required this.text, this.type});
  final double distanceMeters;
  final double seconds;
  final String text;

  /// Geoapify's kind of manoeuvre, such as "Left", "SlightRight" or "Roundabout", when it gave one.
  final String? type;
}

/// Geoapify's directions between two consecutive stops: the road's length, its expected travel time and its steps.
class LegDirections {
  const LegDirections({required this.distanceMeters, required this.seconds, required this.steps});
  final double distanceMeters;
  final double seconds;
  final List<DirectionStep> steps;
}

/// The road between a route's stops, which the leader's phone found with Geoapify and saved with the route (ADR-070):
/// one leg for each pair of consecutive stops, the breakpoints in order and then the destination.
class RoadRoute {
  RoadRoute({required this.mode, required this.legs});
  final RoadMode mode;
  final List<RoadLeg> legs;

  /// The whole road from the first stop to the last.
  double get km => legs.fold(0, (total, leg) => total + leg.distanceMeters) / 1000;

  /// The road route in [json] for a route with [stops] stops, or null when there is none. A road route that does not
  /// fit the stops or cannot be read is left out, so the stops show joined by straight lines rather than not at all.
  static RoadRoute? tryParse(Object? json, {required int stops}) {
    if (json is! Map) return null;
    try {
      final mode = switch (json['mode']) { 'motorcycle' => RoadMode.motorcycle, 'bicycle' => RoadMode.bicycle, _ => null };
      final legs = [
        for (final leg in json['legs'] as List)
          RoadLeg(distanceMeters: ((leg as Map)['distanceMeters'] as num).toInt(), points: decodePolyline(leg['points'] as String)),
      ];
      if (mode == null || legs.isEmpty || legs.length != stops - 1 || legs.any((leg) => leg.points.length < 2)) return null;
      return RoadRoute(mode: mode, legs: legs);
    } on Object {
      return null;
    }
  }

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'legs': [for (final leg in legs) {'distanceMeters': leg.distanceMeters, 'points': encodePolyline(leg.points)}],
  };

  /// Whether [other] is the same road route, as the server would save it.
  bool sameAs(RoadRoute? other) {
    if (other == null || mode != other.mode || legs.length != other.legs.length) return false;
    for (var i = 0; i < legs.length; i++) {
      if (legs[i].distanceMeters != other.legs[i].distanceMeters ||
          encodePolyline(legs[i].points) != encodePolyline(other.legs[i].points)) {
        return false;
      }
    }
    return true;
  }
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
