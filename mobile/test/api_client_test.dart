import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/api/overview.dart';
import 'package:groupify/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const community = '11111111-1111-4111-8111-111111111111';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', 'etag': '"profile-1"'});

void main() {
  test('sends the bearer token and reads communities and the rides across them in one request each', () async {
    final seen = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      seen.add('${request.method} ${request.url.path} ${request.headers['Authorization']}');
      return switch (request.url.path) {
        '/v1/accounts/bootstrap' => json({'accountId': 'x'}),
        '/v1/me/communities' => json({'communities': [{'id': community, 'name': 'Mountain Riders', 'role': 'Leader'}], 'nextCursor': null}),
        '/v1/me/rides' => json({'nextCursor': 'r1', 'rides': [
          {'community': {'id': community, 'name': 'Mountain Riders', 'role': 'Leader'}, 'ride':
            {'id': 'r2', 'communityId': community, 'mode': 'immediate', 'scheduledFor': null, 'state': 'active', 'title': null, 'vehicleType': null,
             'createdAt': '2026-12-01T00:00:00.000Z', 'startedAt': '2026-12-01T01:00:00.000Z', 'endedAt': null, 'joined': true}},
          {'community': {'id': community, 'name': 'Mountain Riders', 'role': 'Leader'}, 'ride':
            {'id': 'r1', 'communityId': community, 'mode': 'scheduled', 'scheduledFor': '2030-01-26T07:00:00.000Z', 'state': 'draft',
             'title': 'Sunday Hills Ride', 'vehicleType': 'motorcycle',
             'createdAt': '2026-12-01T00:00:00.000Z', 'startedAt': null, 'endedAt': null, 'joined': false}},
        ]}),
        _ => json({}, 404),
      };
    }));
    final overview = await loadOverview(api);
    expect(seen.first, 'POST /v1/accounts/bootstrap Bearer token');
    expect(seen.skip(1).toSet(), {'GET /v1/me/communities Bearer token', 'GET /v1/me/rides Bearer token'});
    expect(overview.communities.single.role, CommunityRole.leader);
    expect(overview.upcoming.map((r) => r.ride.id), ['r2', 'r1']);
    expect(overview.upcoming.first.ride.title, 'Live ride');
    expect(overview.upcoming.first.community.name, 'Mountain Riders');
    expect(overview.upcoming.last.ride.title, 'Sunday Hills Ride');
    expect(overview.upcoming.last.ride.vehicleType, RiderType.motorcycle);
    expect(overview.ridesCursor, 'r1');
  });

  test('a ride list that fails to load fails the whole overview, never shows part of it', () async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async =>
      switch (request.url.path) {
        '/v1/accounts/bootstrap' => json({'accountId': 'x'}),
        '/v1/me/communities' => json({'communities': [{'id': community, 'name': 'A', 'role': 'Member'}], 'nextCursor': null}),
        _ => json({'statusCode': 503}, 503),
      }));
    await expectLater(loadOverview(api), throwsA(isA<ApiException>()));
  });

  test('a later page adds only the rides not already shown', () async {
    Map<String, Object?> ride(String id) => {'community': {'id': community, 'name': 'A', 'role': 'Member'}, 'ride': {'id': id,
      'communityId': community, 'mode': 'immediate', 'scheduledFor': null, 'state': 'draft', 'title': null, 'vehicleType': null,
      'createdAt': '2026-12-01T00:00:00.000Z', 'startedAt': null, 'endedAt': null, 'joined': false}};
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async =>
      switch ((request.url.path, request.url.query)) {
        ('/v1/accounts/bootstrap', _) => json({'accountId': 'x'}),
        ('/v1/me/communities', _) => json({'communities': [], 'nextCursor': null}),
        ('/v1/me/rides', '') => json({'rides': [ride('a'), ride('b')], 'nextCursor': 'b'}),
        ('/v1/me/rides', 'after=b') => json({'rides': [ride('b'), ride('c')], 'nextCursor': null}),
        _ => json({}, 404),
      }));
    final overview = await loadOverview(api);
    final more = overview.withMoreRides(await api.myRides(after: overview.ridesCursor));
    expect(more.rides.map((r) => r.ride.id), ['a', 'b', 'c']);
    expect(more.ridesCursor, isNull);
  });

  test('maps an unreachable service to a network failure', () async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
      client: MockClient((_) async => throw http.ClientException('down')));
    await expectLater(api.communities(), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.network)));
  });

  test('a missing profile reads as null', () async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((_) async => json({}, 404)));
    expect(await api.profile(), isNull);
  });

  test('formats ride times like the design', () {
    expect(rideWhen(DateTime(2026, 1, 26, 7)), 'Mon, Jan 26 · 7:00 AM');
    expect(timeAgo(DateTime(2026, 1, 1, 10, 0), DateTime(2026, 1, 1, 10, 12)), '12m ago');
    expect(newRequestKey(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test('creates a titled ride with a canonical UTC time, then replaces its route at the read revision', () async {
    final sent = <String, Object?>{};
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      sent['${request.method} ${request.url.path}'] = request.body.isEmpty ? null : jsonDecode(request.body);
      sent['key'] ??= request.headers['Idempotency-Key'];
      return switch (request.method) {
        'POST' => json({'id': 'r1', 'communityId': community, 'mode': 'scheduled', 'scheduledFor': '2099-01-26T07:00:00.000Z',
          'title': 'Valley Explorer Ride', 'vehicleType': 'bicycle', 'state': 'draft'}, 201),
        _ => json({'id': 'r1', 'communityId': community, 'revision': 1, 'destination': {'latitude': 24.3636, 'longitude': 91.7558}, 'breakpoints': []}),
      };
    }));
    final id = await api.createRide(community, scheduledFor: DateTime.utc(2099, 1, 26, 7, 0, 0, 0, 123), title: 'Valley Explorer Ride',
      vehicleType: RiderType.bicycle, key: 'k-1');
    expect(id, 'r1');
    expect(sent['key'], 'k-1');
    expect(sent['POST /v1/communities/$community/rides'], {'mode': 'scheduled', 'scheduledFor': '2099-01-26T07:00:00.000Z',
      'title': 'Valley Explorer Ride', 'vehicleType': 'bicycle'});
    await api.createRide(community, key: 'k-2');
    expect(sent['POST /v1/communities/$community/rides'], {'mode': 'immediate'});
    final saved = await api.saveRoute(community, 'r1', expectedRevision: 0, destination: const RidePoint(24.3636, 91.7558), breakpoints: const []);
    expect(saved.revision, 1);
    expect(sent['PUT /v1/communities/$community/rides/r1/route'], {'expectedRevision': 0,
      'destination': {'latitude': 24.3636, 'longitude': 91.7558}, 'breakpoints': []});
    // Names go only with the stops that have one.
    await api.saveRoute(community, 'r1', expectedRevision: 1, destination: const RidePoint(24.3636, 91.7558, name: 'Lakeview Point'),
      breakpoints: const [RidePoint(23.8, 90.4), RidePoint(23.9, 90.5, name: 'Riverside Cafe')]);
    expect(sent['PUT /v1/communities/$community/rides/r1/route'], {'expectedRevision': 1,
      'destination': {'latitude': 24.3636, 'longitude': 91.7558, 'name': 'Lakeview Point'},
      'breakpoints': [{'latitude': 23.8, 'longitude': 90.4}, {'latitude': 23.9, 'longitude': 90.5, 'name': 'Riverside Cafe'}]});
  });

  test('canonical instants always carry exactly milliseconds in UTC', () {
    expect(canonicalInstant(DateTime.utc(2099, 1, 1)), '2099-01-01T00:00:00.000Z');
    expect(canonicalInstant(DateTime.utc(2099, 1, 1, 0, 0, 0, 5, 999)), '2099-01-01T00:00:00.005Z');
  });
}
