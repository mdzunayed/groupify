import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'models.dart';

enum ApiFailure { configuration, network, authentication, forbidden, invalid, conflict, notFound, rateLimited, unavailable, protocol }

class ApiException implements Exception {
  ApiException(this.kind, [this.status]);
  final ApiFailure kind;
  final int? status;

  bool get isAccess => kind == ApiFailure.authentication || kind == ApiFailure.forbidden;

  /// A specific, user-facing explanation. "Check your connection" is only said when no response arrived.
  String get message => switch (kind) {
    ApiFailure.network => 'Groupify could not reach its service. Check your connection and that the API is running.',
    ApiFailure.configuration => 'This build is not connected to a Groupify service.',
    ApiFailure.authentication => 'Your session ended. Please sign in again.',
    ApiFailure.forbidden => 'Your account cannot access this.',
    ApiFailure.invalid => 'Check the details and try again.',
    ApiFailure.conflict => 'This changed in the meantime. Refresh and try again.',
    ApiFailure.rateLimited => 'Too many attempts. Please wait and try again.',
    ApiFailure.protocol => 'Groupify received an unexpected response.',
    _ => 'The Groupify service is temporarily unavailable. Please try again shortly.',
  };

  @override
  String toString() => 'ApiException($kind, $status)';
}

/// Thin client over the existing NestJS REST API. Every call sends the bearer session token and never follows redirects.
class ApiClient {
  ApiClient({required this.tokenProvider, http.Client? client, String? baseUrl})
      : _http = client ?? http.Client(), _base = baseUrl ?? apiBaseUrl;
  final String? Function() tokenProvider;
  final http.Client _http;
  final String _base;

  Uri _uri(String path) {
    if (_base.isEmpty) throw ApiException(ApiFailure.configuration);
    return Uri.parse('$_base$path');
  }

  Future<http.Response> _send(String method, String path, {Object? body, bool auth = true, String? token,
      Map<String, String> extra = const {}, Uint8List? bytes, String? contentType}) async {
    final bearer = token ?? (auth ? tokenProvider() : null);
    if (auth && (bearer == null || bearer.isEmpty)) throw ApiException(ApiFailure.authentication);
    final request = http.Request(method, _uri(path))
      ..followRedirects = false
      ..headers.addAll({
        'Accept': 'application/json',
        'Cache-Control': 'no-store',
        if (body != null || bytes != null) 'Content-Type': contentType ?? 'application/json',
        if (bearer != null) 'Authorization': 'Bearer $bearer',
        ...extra,
      });
    if (bytes != null) {
      // Raw bytes keep the exact Content-Type: the http package adds a charset only to string bodies.
      request.bodyBytes = bytes;
    } else if (body != null) {
      request.body = jsonEncode(body);
    }
    http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 20)));
    } catch (_) {
      throw ApiException(ApiFailure.network);
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) return response;
    throw ApiException(switch (status) {
      400 || 413 || 415 => ApiFailure.invalid,
      401 => ApiFailure.authentication,
      403 => ApiFailure.forbidden,
      404 => ApiFailure.notFound,
      409 || 412 => ApiFailure.conflict,
      429 => ApiFailure.rateLimited,
      >= 300 && < 400 => ApiFailure.protocol,
      _ => ApiFailure.unavailable,
    }, status);
  }

  Future<dynamic> _json(String method, String path, {Object? body, bool auth = true, String? token, Map<String, String> extra = const {}}) async {
    final response = await _send(method, path, body: body, auth: auth, token: token, extra: extra);
    if (response.statusCode == 204 || response.body.isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } catch (_) {
      throw ApiException(ApiFailure.protocol);
    }
  }

  T _parse<T>(T Function() read) {
    try {
      return read();
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(ApiFailure.protocol);
    }
  }

  // ---- Authentication (development username/password + test OTP) ----

  Future<String> register(String username, String displayName, String password) async {
    final data = await _json('POST', '/v1/auth/register', auth: false, body: {'username': username, 'displayName': displayName, 'password': password});
    return _parse(() => data['challengeId'] as String);
  }

  Future<String> login(String username, String password) async {
    final data = await _json('POST', '/v1/auth/login', auth: false, body: {'username': username, 'password': password});
    return _parse(() => data['challengeId'] as String);
  }

  Future<({String token, Account account})> verify(String challengeId, String code) async =>
      _session(await _json('POST', '/v1/auth/verify', auth: false, body: {'challengeId': challengeId, 'code': code}));

  ({String token, Account account}) _session(Object? data) => _parse(() {
    final map = data as Map;
    final token = map['accessToken'] as String;
    final account = Account.tryParse(map['account']);
    if (account == null || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(token)) throw const FormatException();
    return (token: token, account: account);
  });

  // ---- Phone sign-in (development servers: no SMS is sent and the code is 222222 until a provider is approved) ----

  /// Sends a sign-in code to [phone] (international form). The answer is the same whether or not it has an account.
  Future<String> startPhone(String phone) async =>
      _challenge(await _json('POST', '/v1/auth/phone/challenge', auth: false, body: {'phone': phone}));

  /// Checks the code. A number with an account signs in; null means a new number, which [registerPhone] turns into an
  /// account with the same challenge.
  Future<({String token, Account account})?> verifyPhone(String challengeId, String code) async {
    final data = await _json('POST', '/v1/auth/phone/verify', auth: false, body: {'challengeId': challengeId, 'code': code});
    return _parse(() {
      final map = data as Map;
      if (map['status'] == 'newAccount' && map.length == 1) return null;
      if (map['status'] != 'signedIn') throw const FormatException('status');
      return _session(map);
    });
  }

  /// Creates an account without a password for the number that [verifyPhone] found new, and signs it in.
  Future<({String token, Account account})> registerPhone(String challengeId, String username, String displayName) async =>
      _session(await _json('POST', '/v1/auth/phone/register', auth: false,
        body: {'challengeId': challengeId, 'username': username, 'displayName': displayName}));

  /// Sends a code to a phone number to add to the signed-in account, or to change its number to.
  Future<String> startPhoneLink(String phone) async =>
      _challenge(await _json('POST', '/v1/auth/phone/link/challenge', body: {'phone': phone}));

  /// Adds the number to the account and returns the account as it is now.
  Future<Account> confirmPhoneLink(String challengeId, String code) async {
    final data = await _json('POST', '/v1/auth/phone/link/confirm', body: {'challengeId': challengeId, 'code': code});
    return _parse(() => Account.tryParse(data) ?? (throw const FormatException()));
  }

  Future<Account> session(String token) async {
    final data = await _json('GET', '/v1/auth/session', auth: false, token: token);
    return _parse(() => Account.tryParse(data) ?? (throw const FormatException()));
  }

  Future<void> logout(String token) => _send('POST', '/v1/auth/logout', auth: false, token: token);

  // ---- Account deactivation, deletion request and recovery (development and test servers only) ----

  /// Checks the password of the signed-in account and returns a code challenge for deactivation. An account without a
  /// password passes null, and the code goes to its phone.
  Future<String> startDeactivation(String? password) async => _challenge(await _json('POST',
    '/v1/auth/deactivation/challenge', body: {'password': ?password}));

  /// Deactivates the signed-in account, which revokes every session. Returns the end of the 30-day recovery period.
  Future<DateTime> confirmDeactivation(String challengeId, String code) async {
    final data = await _json('POST', '/v1/auth/deactivation/confirm', body: {'challengeId': challengeId, 'code': code});
    return _parse(() => _closed(data, deletion: false));
  }

  /// Checks the password again and returns a separate code challenge that only a deletion request accepts.
  Future<String> startDeletion(String? password) async => _challenge(await _json('POST',
    '/v1/auth/deletion/challenge', body: {'password': ?password}));

  /// Deactivates the account and queues its erasure for the end of the recovery period, which it returns. Nothing is
  /// erased yet when this answers.
  Future<DateTime> confirmDeletion(String challengeId, String code) async {
    final data = await _json('POST', '/v1/auth/deletion/confirm', body: {'challengeId': challengeId, 'code': code});
    return _parse(() => _closed(data, deletion: true));
  }

  /// Starts recovery of a deactivated account inside its recovery period. The server gives the same answer for a wrong
  /// password, an active account and a closed period.
  Future<String> startRecovery(String username, String password) async => _challenge(await _json('POST',
    '/v1/auth/recovery/challenge', auth: false, body: {'username': username, 'password': password}));

  /// Starts recovery of a deactivated account made with a phone number; the code goes to that phone. The answer is the
  /// same when no recoverable account has the number, and then no code comes.
  Future<String> startPhoneRecovery(String phone) async => _challenge(await _json('POST',
    '/v1/auth/recovery/challenge', auth: false, body: {'phone': phone}));

  /// Restores the account. It issues no session: the rider signs in again.
  Future<void> confirmRecovery(String challengeId, String code) async {
    final data = await _json('POST', '/v1/auth/recovery/confirm', auth: false, body: {'challengeId': challengeId, 'code': code});
    _parse(() {
      if (data is! Map || data.length != 1 || data['recovered'] != true) throw const FormatException('recovery');
    });
  }

  String _challenge(Object? data) => _parse(() {
    final id = (data as Map)['challengeId'] as String;
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(id)) {
      throw const FormatException('challenge');
    }
    return id;
  });

  DateTime _closed(Object? data, {required bool deletion}) {
    final map = data as Map;
    if (map['deactivated'] != true || map.length != (deletion ? 3 : 2) || (deletion && map['erasurePending'] != true)) {
      throw const FormatException('closure');
    }
    return DateTime.parse(map['recoveryUntil'] as String).toLocal();
  }

  // ---- Communities and rides ----

  /// The rider's Groupify account id (from bootstrap). Ride locations and chat identify riders by this id,
  /// which differs from the sign-in account id.
  String? appAccountId;

  /// Creates or resolves the caller's Groupify account and remembers its id.
  Future<String> bootstrap() async {
    final data = await _json('POST', '/v1/accounts/bootstrap');
    final id = _parse(() => data['accountId'] as String);
    appAccountId = id;
    return id;
  }

  String _cursor(String? after) => after == null ? '' : '?after=${Uri.encodeQueryComponent(after)}';

  Future<Page<Community>> communities({String? after}) async {
    final data = await _json('GET', '/v1/me/communities${_cursor(after)}');
    return _parse(() => Page((data['communities'] as List).map((e) => Community.fromJson(e as Map<String, dynamic>)).toList(),
      data['nextCursor'] as String?));
  }

  Future<Community> createCommunity(String name, String key) async {
    final data = await _json('POST', '/v1/communities', body: {'name': name}, extra: {'Idempotency-Key': key});
    return _parse(() => Community.fromJson(data as Map<String, dynamic>));
  }

  /// Replaces the community description (Leader or Co-leader). Empty text clears it; the server's tidied text is returned.
  Future<String?> setCommunityDescription(String communityId, String text) async {
    final data = await _json('PUT', '/v1/communities/$communityId/description', body: {'description': text});
    return _parse(() => data['description'] as String?);
  }

  /// One page (up to 50) of public communities the rider is not in (ADR-083), optionally only those whose name contains
  /// [search].
  Future<Page<DiscoveredCommunity>> discoverCommunities({String? search, String? after}) async {
    final query = {if (search != null && search.trim().isNotEmpty) 'q': search.trim(), 'after': ?after};
    final data = await _json('GET', Uri(path: '/v1/discover/communities', queryParameters: query.isEmpty ? null : query).toString());
    return _parse(() => Page((data['communities'] as List).map((e) => DiscoveredCommunity.fromJson(e as Map<String, dynamic>)).toList(),
      data['nextCursor'] as String?));
  }

  /// Joins a public community as a Member, or returns the rider's membership if they are in it already.
  Future<Community> joinCommunity(String communityId) async {
    final data = await _json('POST', '/v1/communities/$communityId/join', body: const {});
    return _parse(() => Community.fromJson(data as Map<String, dynamic>));
  }

  /// Leaves a community (ADR-085): off its active rides and out of going to its planned ones. A Leader cannot leave
  /// (conflict), and nor can a rider whose SOS there is still open.
  Future<void> leaveCommunity(String communityId) => _json('POST', '/v1/communities/$communityId/leave', body: const {});

  /// Removes a member (ADR-085): a Leader removes a Co-leader or Member, a Co-leader removes a Member.
  Future<void> removeMember(String communityId, String accountId) =>
      _json('DELETE', '/v1/communities/$communityId/members/$accountId', body: const {});

  /// Makes a 7-day invite code for a community (Leader or Co-leader).
  Future<Invitation> createInvitation(String communityId) async {
    final data = await _json('POST', '/v1/communities/$communityId/invitations', body: const {});
    return _parse(() => Invitation.fromJson(data as Map<String, dynamic>));
  }

  /// The community an invite code is for, or notFound when the code does not work (any more).
  Future<InvitedCommunity> previewInvitation(String code) async {
    final data = await _json('GET', '/v1/invitations/${Uri.encodeComponent(code.trim())}');
    return _parse(() => InvitedCommunity.fromJson(data as Map<String, dynamic>));
  }

  /// Joins the community an invite code is for as a Member, or returns the rider's membership if they are in it already.
  Future<Community> acceptInvitation(String code) async {
    final data = await _json('POST', '/v1/invitations/${Uri.encodeComponent(code.trim())}/accept', body: const {});
    return _parse(() => Community.fromJson(data as Map<String, dynamic>));
  }

  /// Makes a community public or private (Leader only).
  Future<CommunityVisibility> setCommunityVisibility(String communityId, CommunityVisibility visibility) async {
    final data = await _json('PUT', '/v1/communities/$communityId/visibility', body: {'visibility': visibility.name});
    return _parse(() => parseVisibility(data['visibility']) ?? (throw const FormatException('visibility')));
  }

  /// One page (up to 20) of a community's announcements, newest first.
  Future<Page<Announcement>> announcements(String communityId, {String? after}) async {
    final data = await _json('GET', '/v1/communities/$communityId/announcements${_cursor(after)}');
    return _parse(() => Page((data['announcements'] as List).map((e) => Announcement.fromJson(e as Map<String, dynamic>)).toList(),
      data['nextCursor'] as String?));
  }

  /// Posts an announcement (Leader or Co-leader). Retrying with the same key and text returns the first one, not a copy.
  Future<Announcement> postAnnouncement(String communityId, {required String requestKey, required String title, required String body}) async {
    final data = await _json('POST', '/v1/communities/$communityId/announcements',
      body: {'requestKey': requestKey, 'title': title, 'body': body});
    return _parse(() => Announcement.fromJson(data as Map<String, dynamic>));
  }

  /// One page (up to 50) of a community's members, Leader first, then Co-leaders, then Members.
  Future<Page<Member>> members(String communityId, {String? after}) async {
    final data = await _json('GET', '/v1/communities/$communityId/members${_cursor(after)}');
    return _parse(() => Page((data['members'] as List).map((e) => Member.fromJson(e as Map<String, dynamic>)).toList(),
      data['nextCursor'] as String?));
  }

  /// A member's picture, or null when they have none or are no longer a member.
  Future<Uint8List?> memberPhoto(String communityId, String accountId) async {
    final bearer = tokenProvider();
    if (bearer == null) throw ApiException(ApiFailure.authentication);
    http.Response response;
    try {
      response = await _http.get(_uri('/v1/communities/$communityId/members/$accountId/photo'),
        headers: {'Authorization': 'Bearer $bearer', 'Accept': 'image/png', 'Cache-Control': 'no-store'});
    } catch (_) {
      throw ApiException(ApiFailure.network);
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw ApiException(ApiFailure.unavailable, response.statusCode);
    return response.bodyBytes;
  }

  Future<RideRiders> participants(String communityId, String rideId) async {
    final data = await _json('GET', '/v1/communities/$communityId/rides/$rideId/participants');
    return _parse(() => RideRiders((data['participants'] as List).map((e) => Member.fromJson(e as Map<String, dynamic>)).toList(),
      data['others'] as int,
      plannedBy: data['plannedBy'] == null ? null : Member.fromJson(data['plannedBy'] as Map<String, dynamic>)));
  }

  Future<({CommunityRole role, Page<Ride> rides})> rides(String communityId, {String? after}) async {
    final data = await _json('GET', '/v1/communities/$communityId/rides${_cursor(after)}');
    return _parse(() => (role: parseRole(data['role']),
      rides: Page((data['rides'] as List).map((e) => Ride.fromJson(e as Map<String, dynamic>)).toList(), data['nextCursor'] as String?)));
  }

  Future<Page<RideHistoryEntry>> history(String communityId, {String? after}) async {
    final data = await _json('GET', '/v1/communities/$communityId/rides/history${_cursor(after)}');
    return _parse(() => Page((data['rides'] as List).map((e) => RideHistoryEntry.fromJson(e as Map<String, dynamic>)).toList(),
      data['nextCursor'] as String?));
  }

  Future<RideStatistics> statistics(String communityId) async {
    return _statistics(await _json('GET', '/v1/communities/$communityId/rides/history/stats'));
  }

  /// One page (up to 50) of live and planned rides across every community the rider belongs to (ADR-080): live rides
  /// first, then planned rides soonest first. Each names its community and the rider's role there.
  Future<Page<CommunityRide>> myRides({String? after}) async {
    final data = await _json('GET', '/v1/me/rides${_cursor(after)}');
    return _parse(() => Page((data['rides'] as List).map((e) {
      final entry = e as Map<String, dynamic>;
      return CommunityRide(Ride.fromJson(entry['ride'] as Map<String, dynamic>), Community.fromJson(entry['community'] as Map<String, dynamic>));
    }).toList(), data['nextCursor'] as String?));
  }

  /// One page (up to 50) of finished rides the rider joined, across their communities, the latest first (ADR-080).
  Future<Page<CommunityHistory>> myHistory({String? after}) async {
    final data = await _json('GET', '/v1/me/rides/history${_cursor(after)}');
    return _parse(() => Page((data['rides'] as List).map((e) {
      final entry = e as Map<String, dynamic>;
      return CommunityHistory(RideHistoryEntry.fromJson(entry), Community.fromJson(entry['community'] as Map<String, dynamic>));
    }).toList(), data['nextCursor'] as String?));
  }

  /// One page (up to 20) of what happened across the rider's communities, newest first (ADR-082): rides planned, started
  /// and ended, and announcements. Kinds this app does not know are left out.
  Future<Page<ActivityItem>> myActivity({String? after}) async {
    final data = await _json('GET', '/v1/me/activity${_cursor(after)}');
    return _parse(() => Page([
      for (final e in data['activity'] as List) ?ActivityItem.fromJson(e as Map<String, dynamic>),
    ], data['nextCursor'] as String?));
  }

  /// The totals of [myHistory]: every finished ride the rider joined in the communities they belong to now.
  Future<RideStatistics> myStatistics() async => _statistics(await _json('GET', '/v1/me/rides/history/stats'));

  RideStatistics _statistics(dynamic data) => _parse(() => RideStatistics(completedRides: data['completedRides'] as int,
    totalDurationSeconds: data['totalDurationSeconds'] as int, measuredRides: data['measuredRides'] as int? ?? 0,
    totalDistanceMeters: data['totalDistanceMeters'] as int? ?? 0));

  Future<({CommunityRole role, Ride ride})> ride(String communityId, String rideId) async {
    final data = await _json('GET', '/v1/communities/$communityId/rides/$rideId');
    return _parse(() => (role: parseRole(data['role']), ride: Ride.fromJson(data['ride'] as Map<String, dynamic>)));
  }

  /// Creates a draft ride. `scheduledFor` null means an immediate ride. The key makes a retry return the same ride,
  /// so a retry must send the same title, type and time.
  Future<String> createRide(String communityId, {DateTime? scheduledFor, String? title, RiderType? vehicleType, required String key}) async {
    final body = <String, Object>{
      'mode': scheduledFor == null ? 'immediate' : 'scheduled',
      if (scheduledFor != null) 'scheduledFor': canonicalInstant(scheduledFor),
      'title': ?title,
      if (vehicleType != null) 'vehicleType': vehicleType.name,
    };
    final data = await _json('POST', '/v1/communities/$communityId/rides', body: body, extra: {'Idempotency-Key': key});
    return _parse(() => data['id'] as String);
  }

  /// Replaces a planned ride's whole route. `expectedRevision` must match the saved route, or the server answers with a conflict.
  /// Saves the stops and, when [road] is given, the road between them. A save without a road clears the saved one.
  Future<RoutePlan> saveRoute(String communityId, String rideId,
      {required int expectedRevision, required RidePoint? destination, required List<RidePoint> breakpoints, RoadRoute? road}) async {
    Map<String, Object> point(RidePoint p) => {'latitude': p.latitude, 'longitude': p.longitude, 'name': ?p.name};
    final data = await _json('PUT', '/v1/communities/$communityId/rides/$rideId/route', body: {
      'expectedRevision': expectedRevision,
      'destination': destination == null ? null : point(destination),
      'breakpoints': [for (final p in breakpoints) point(p)],
      'road': ?road?.toJson(),
    });
    return _parse(() => RoutePlan.fromJson(data as Map<String, dynamic>));
  }

  // ---- Saved routes: the rider's own (ADR-078) ----

  /// The rider's saved routes, newest first.
  Future<List<SavedRoute>> savedRoutes() async {
    final data = await _json('GET', '/v1/me/routes');
    return _parse(() => [for (final e in data['routes'] as List) SavedRoute.fromJson(e as Map<String, dynamic>)]);
  }

  /// Saves a route under [name]. A rider keeps at most 50; one more is refused as a conflict.
  Future<SavedRoute> saveRouteForLater(String name, {required RidePoint? destination, required List<RidePoint> breakpoints, RoadRoute? road}) async {
    Map<String, Object> point(RidePoint p) => {'latitude': p.latitude, 'longitude': p.longitude, 'name': ?p.name};
    final data = await _json('POST', '/v1/me/routes', body: {
      'name': name,
      'destination': destination == null ? null : point(destination),
      'breakpoints': [for (final p in breakpoints) point(p)],
      'road': ?road?.toJson(),
    });
    return _parse(() => SavedRoute.fromJson(data as Map<String, dynamic>));
  }

  Future<void> deleteSavedRoute(String id) => _send('DELETE', '/v1/me/routes/$id');

  Future<void> rideCommand(String communityId, String rideId, String action) =>
      _json('POST', '/v1/communities/$communityId/rides/$rideId/$action', body: const {});

  /// Says this rider is (or is no longer) going to a planned ride, and returns how many members are now going.
  Future<int> setGoing(String communityId, String rideId, bool going) async {
    final data = await _json(going ? 'PUT' : 'DELETE', '/v1/communities/$communityId/rides/$rideId/going', body: const {});
    return _parse(() {
      if (data['going'] != going) throw const FormatException('going');
      return (data['participantCount'] as num).toInt();
    });
  }

  Future<RoutePlan> route(String communityId, String rideId) async {
    final data = await _json('GET', '/v1/communities/$communityId/rides/$rideId/route');
    return _parse(() => RoutePlan.fromJson(data as Map<String, dynamic>));
  }

  // ---- Live ride: location consent, samples, rider positions and chat ----

  String _ride(String communityId, String rideId) => '/v1/communities/$communityId/rides/$rideId';

  Future<bool> locationConsent(String communityId, String rideId) async {
    final data = await _json('GET', '${_ride(communityId, rideId)}/location-consent');
    return _parse(() => data['consented'] as bool);
  }

  /// Grants (only while joined to the active ride) or revokes this rider's consent to share location on the ride.
  Future<bool> setLocationConsent(String communityId, String rideId, bool consented) async {
    final data = await _json('PUT', '${_ride(communityId, rideId)}/location-consent', body: {'consented': consented});
    return _parse(() => data['consented'] as bool);
  }

  /// Uploads one consented point. A receipt means the server stored it, not that any rider saw it.
  Future<DateTime> uploadLocation(String communityId, String rideId, {required String sampleId, required DateTime capturedAt,
      required double latitude, required double longitude, required double accuracyM}) async {
    final data = await _json('POST', '${_ride(communityId, rideId)}/location-samples', body: {
      'sampleId': sampleId,
      'capturedAt': canonicalInstant(capturedAt),
      'latitude': latitude,
      'longitude': longitude,
      'accuracyM': accuracyM,
    });
    return _parse(() => DateTime.parse(data['receivedAt'] as String).toLocal());
  }

  /// Recent positions of consenting riders on an active ride. Pages are drained up to [maxPages]; a longer list fails
  /// instead of being shown as complete.
  Future<List<RiderLocation>> riderLocations(String communityId, String rideId, {int maxPages = 20}) async {
    final all = <RiderLocation>[];
    String? after;
    for (var page = 0; page < maxPages; page++) {
      final data = await _json('GET', '${_ride(communityId, rideId)}/locations${_cursor(after)}');
      final next = _parse(() {
        all.addAll((data['locations'] as List).map((e) => RiderLocation.fromJson(e as Map<String, dynamic>)));
        return data['nextCursor'] as String?;
      });
      if (next == null) return all;
      after = next;
    }
    throw ApiException(ApiFailure.protocol);
  }

  /// The latest (up to 50) messages of an active ride, oldest first.
  Future<List<ChatMessage>> chatMessages(String communityId, String rideId) async {
    final data = await _json('GET', '${_ride(communityId, rideId)}/messages?latest=1');
    return _parse(() => (data['messages'] as List).map((e) => ChatMessage.fromJson(e as Map<String, dynamic>)).toList());
  }

  /// Stores one message. Retrying with the same key and text returns the original message instead of a duplicate.
  Future<ChatMessage> sendChatMessage(String communityId, String rideId, {required String requestKey, required String text,
      bool announcement = false}) async {
    final data = await _json('POST', '${_ride(communityId, rideId)}/messages${announcement ? '/announcements' : ''}',
      body: {'requestKey': requestKey, 'text': text});
    return _parse(() => ChatMessage.fromJson(data['message'] as Map<String, dynamic>));
  }

  /// Reports that targeted messages reached this app ("delivered") or were shown and confirmed ("read").
  Future<void> acknowledgeChat(String communityId, String rideId, List<String> messageIds, {String status = 'delivered'}) =>
      _json('POST', '${_ride(communityId, rideId)}/messages/receipts', body: {'messageIds': messageIds, 'status': status});

  /// For the sender only: how many riders a message was sent to, and how many of their apps acknowledged it.
  Future<ChatReceipts> chatReceipts(String communityId, String rideId, String messageId) async {
    final data = await _json('GET', '${_ride(communityId, rideId)}/messages/$messageId/receipts');
    return _parse(() => ChatReceipts(intended: data['intendedRecipients'] as int, delivered: data['deliveredRecipients'] as int,
      read: data['readRecipients'] as int));
  }

  /// SOS records of a completed ride the caller joined (404 when they never joined it).
  Future<Page<EmergencyRecord>> emergencyHistory(String communityId, String rideId, {String? after}) async {
    final data = await _json('GET', '/v1/communities/$communityId/rides/$rideId/emergencies/history${_cursor(after)}');
    return _parse(() => Page((data['emergencies'] as List).map((e) => EmergencyRecord.fromJson(e as Map<String, dynamic>)).toList(),
      data['nextCursor'] as String?));
  }

  // ---- SOS on an active ride ----

  /// Records an SOS from this rider. Sending the same key again returns the same record, so a retry cannot create a
  /// second SOS. The answer means the server stored it; it never says that any rider was alerted.
  Future<EmergencyRecord> activateEmergency(String communityId, String rideId, String requestKey) async {
    final data = await _json('POST', '${_ride(communityId, rideId)}/emergencies', body: {'requestKey': requestKey});
    return _parse(() {
      if (data['deliveryStatus'] != 'unconfirmed') throw const FormatException('deliveryStatus');
      final record = EmergencyRecord.fromJson(data['emergency'] as Map<String, dynamic>);
      if (record.rideId.toLowerCase() != rideId.toLowerCase()) throw const FormatException('rideId');
      return record;
    });
  }

  /// Every unresolved SOS on the ride, newest first, with how the caller relates to each and any attached last-known
  /// point. Pages are drained up to [maxPages]; a longer list fails instead of being shown as complete.
  Future<List<EmergencyRecord>> activeEmergencies(String communityId, String rideId, {int maxPages = 20}) async {
    final all = <EmergencyRecord>[];
    String? after;
    for (var page = 0; page < maxPages; page++) {
      final data = await _json('GET', '${_ride(communityId, rideId)}/emergencies/active${_cursor(after)}');
      final next = _parse(() {
        for (final item in data['emergencies'] as List) {
          final record = EmergencyRecord.fromJson(item as Map<String, dynamic>);
          if (record.relation == null || record.resolved) throw const FormatException('emergency');
          all.add(record);
        }
        return data['nextCursor'] as String?;
      });
      if (next == null) return all;
      after = next;
    }
    throw ApiException(ApiFailure.protocol);
  }

  /// Reports that this app showed SOS records it was meant to receive. It does not say a person saw them.
  Future<void> acknowledgeEmergencies(String communityId, String rideId, List<String> emergencyIds) =>
      _json('POST', '${_ride(communityId, rideId)}/emergencies/receipts', body: {'emergencyIds': emergencyIds});

  /// For the rider who sent the SOS only, while they are on the active ride.
  Future<EmergencyReceipts> emergencyReceipts(String communityId, String rideId, String emergencyId) async {
    final data = await _json('GET', '${_ride(communityId, rideId)}/emergencies/$emergencyId/receipts');
    return _parse(() {
      final intended = data['intendedRecipients'] as int, acknowledged = data['foregroundAcknowledgedRecipients'] as int;
      if (intended < 0 || acknowledged < 0 || acknowledged > intended) throw const FormatException('receipts');
      return EmergencyReceipts(intended: intended, acknowledged: acknowledged);
    });
  }

  /// Marks an SOS resolved. Only a Leader or Co-leader may; repeating it returns the first resolution.
  Future<EmergencyRecord> resolveEmergency(String communityId, String rideId, String emergencyId) async {
    final data = await _json('POST', '${_ride(communityId, rideId)}/emergencies/$emergencyId/resolve', body: const {});
    return _parse(() {
      final record = EmergencyRecord.fromJson(data as Map<String, dynamic>);
      if (record.id.toLowerCase() != emergencyId.toLowerCase() || !record.resolved) throw const FormatException('resolve');
      return record;
    });
  }

  // ---- Push-to-talk floor control (no audio yet) ----

  /// Who holds the ride's push-to-talk floor, or null when nobody does.
  Future<FloorHolder?> floor(String communityId, String rideId) async {
    final data = await _json('GET', '${_ride(communityId, rideId)}/speaker');
    return _parse(() => _floorHolder(data, rideId));
  }

  /// Takes the floor for [sessionId]. Repeating it with the same session returns the same claim. A Leader or Co-leader
  /// replaces a Member; any other held floor is a conflict.
  Future<FloorHolder> claimFloor(String communityId, String rideId, String sessionId) async {
    final data = await _json('POST', '${_ride(communityId, rideId)}/speaker/claim', body: {'sessionId': sessionId});
    return _parse(() {
      final holder = _floorHolder(data, rideId);
      if (holder == null || holder.control?.sessionId != sessionId.toLowerCase()) throw const FormatException('claim');
      return holder;
    });
  }

  /// Gives the floor back. False means it had already changed hands or been released, and nothing changed.
  Future<bool> releaseFloor(String communityId, String rideId, FloorControl control) async {
    final data = await _json('POST', '${_ride(communityId, rideId)}/speaker/release',
      body: {'sessionId': control.sessionId, 'fence': control.fence});
    return _parse(() => data['released'] as bool);
  }

  FloorHolder? _floorHolder(dynamic data, String rideId) {
    if ((data['rideId'] as String).toLowerCase() != rideId.toLowerCase()) throw const FormatException('rideId');
    final speaker = data['speaker'];
    return speaker == null ? null : FloorHolder.fromJson(speaker as Map<String, dynamic>);
  }

  // ---- Profile ----

  Future<Profile?> profile() async {
    try {
      final response = await _send('GET', '/v1/me/profile');
      final Profile profile = _parse(() => _profile(jsonDecode(response.body) as Map<String, dynamic>, response.headers['etag']));
      return profile;
    } on ApiException catch (error) {
      if (error.kind == ApiFailure.notFound) return null;
      rethrow;
    }
  }

  Future<Profile> saveProfile({required String displayName, required RiderType riderType, String? vehicleDescription, Profile? current}) async {
    final body = {'displayName': displayName, 'riderType': riderType.name, 'vehicleDescription': vehicleDescription};
    final response = current == null
        ? await _send('POST', '/v1/me/profile', body: body)
        : await _send('PATCH', '/v1/me/profile', body: body, extra: {'If-Match': current.etag});
    return _parse(() => _profile(jsonDecode(response.body) as Map<String, dynamic>, response.headers['etag']));
  }

  Profile _profile(Map<String, dynamic> json, String? etag) => Profile(
    displayName: json['displayName'] as String,
    riderType: json['riderType'] == 'motorcycle' ? RiderType.motorcycle : RiderType.bicycle,
    vehicleDescription: json['vehicleDescription'] as String?,
    etag: etag ?? (throw const FormatException()),
    memberSince: Profile.parseMonth(json['memberSince']),
  );

  /// Saves a JPEG or PNG profile picture of at most [maxPhotoBytes]. The server crops it to a 512 px square from its
  /// centre and keeps a clean PNG copy without the photo's metadata. It needs saved rider details (404 otherwise).
  Future<void> saveProfilePhoto(Uint8List bytes) async {
    final type = photoType(bytes);
    if (type == null || bytes.length > maxPhotoBytes) throw ApiException(ApiFailure.invalid);
    final response = await _send('PUT', '/v1/me/profile/photo', bytes: bytes, contentType: type);
    _parse(() {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['updated'] != true || !RegExp(r'^[0-9a-f]{64}$').hasMatch(data['digest'] as String)) {
        throw const FormatException('photo');
      }
    });
  }

  /// Removes the profile picture. Removing a picture that is already gone succeeds.
  Future<void> removeProfilePhoto() async {
    final response = await _send('DELETE', '/v1/me/profile/photo');
    if (response.statusCode != 204) throw ApiException(ApiFailure.protocol, response.statusCode);
  }

  Future<Uint8List?> profilePhoto() async {
    final bearer = tokenProvider();
    if (bearer == null) throw ApiException(ApiFailure.authentication);
    http.Response response;
    try {
      response = await _http.get(_uri('/v1/me/profile/photo'), headers: {'Authorization': 'Bearer $bearer', 'Accept': 'image/png', 'Cache-Control': 'no-store'});
    } catch (_) {
      throw ApiException(ApiFailure.network);
    }
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw ApiException(ApiFailure.unavailable, response.statusCode);
    return response.bodyBytes;
  }
}

/// The largest picture the server accepts.
const maxPhotoBytes = 3000000;

/// 'image/jpeg' or 'image/png' from the file's first bytes, or null for any other format.
String? photoType(Uint8List bytes) {
  if (bytes.length < 16) return null;
  if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) return 'image/jpeg';
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  for (var i = 0; i < png.length; i++) {
    if (bytes[i] != png[i]) return null;
  }
  return 'image/png';
}

/// A random RFC 4122 v4 identifier for idempotency keys.
String newRequestKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// UTC instant with exactly millisecond precision ("2099-01-01T07:00:00.000Z"), the only form the backend accepts.
String canonicalInstant(DateTime time) {
  final utc = time.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day, utc.hour, utc.minute, utc.second, utc.millisecond).toIso8601String();
}
