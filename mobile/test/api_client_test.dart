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
  test('sends the bearer token and reads communities and rides', () async {
    final seen = <String>[];
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      seen.add('${request.method} ${request.url.path} ${request.headers['Authorization']}');
      return switch (request.url.path) {
        '/v1/accounts/bootstrap' => json({'accountId': 'x'}),
        '/v1/me/communities' => json({'communities': [{'id': community, 'name': 'Mountain Riders', 'role': 'Leader'}], 'nextCursor': null}),
        '/v1/communities/$community/rides' => json({'role': 'Leader', 'nextCursor': null, 'rides': [
          {'id': 'r1', 'communityId': community, 'mode': 'scheduled', 'scheduledFor': '2030-01-26T07:00:00.000Z', 'state': 'draft',
           'title': 'Sunday Hills Ride', 'vehicleType': 'motorcycle',
           'createdAt': '2026-12-01T00:00:00.000Z', 'startedAt': null, 'endedAt': null, 'joined': false},
          {'id': 'r2', 'communityId': community, 'mode': 'immediate', 'scheduledFor': null, 'state': 'active', 'title': null, 'vehicleType': null,
           'createdAt': '2026-12-01T00:00:00.000Z', 'startedAt': '2026-12-01T01:00:00.000Z', 'endedAt': null, 'joined': true},
        ]}),
        _ => json({}, 404),
      };
    }));
    final overview = await loadOverview(api);
    expect(seen.first, 'POST /v1/accounts/bootstrap Bearer token');
    expect(overview.communities.single.role, CommunityRole.leader);
    expect(overview.upcoming.map((r) => r.ride.id), ['r2', 'r1']);
    expect(overview.upcoming.first.ride.title, 'Live ride');
    expect(overview.upcoming.last.ride.title, 'Sunday Hills Ride');
    expect(overview.upcoming.last.ride.vehicleType, RiderType.motorcycle);
    expect(overview.partial, isFalse);
  });

  test('a community that fails to load is reported as partial, not empty', () async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async =>
      switch (request.url.path) {
        '/v1/accounts/bootstrap' => json({'accountId': 'x'}),
        '/v1/me/communities' => json({'communities': [{'id': community, 'name': 'A', 'role': 'Member'}], 'nextCursor': null}),
        _ => json({'statusCode': 503}, 503),
      }));
    final overview = await loadOverview(api);
    expect(overview.partial, isTrue);
    expect(overview.rides, isEmpty);
  });

  test('maps an unreachable service to a network failure', () async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token',
      client: MockClient((_) async => throw http.ClientException('down')));
    await expectLater(api.communities(), throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.network)));
  });

  test('bootstrap runs once per session: concurrent callers share it, a failure is retried, a new session asks again', () async {
    var session = 'token-a', status = 503, bootstraps = 0;
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => session, client: MockClient((request) async {
      switch (request.url.path) {
        case '/v1/accounts/bootstrap':
          bootstraps++;
          return status == 200 ? json({'accountId': 'acct-$session'}) : json({'statusCode': status}, status);
        case '/v1/me/communities':
          return json({'communities': [], 'nextCursor': null});
      }
      return json({}, 404);
    }));

    // Home, Groups, Rides, Profile and Settings all load at sign-in.
    final failed = await Future.wait([for (var i = 0; i < 5; i++) loadOverview(api).then<Object?>((_) => null, onError: (Object e) => e)]);
    expect(bootstraps, 1);
    expect(failed, everyElement(isA<ApiException>().having((e) => e.kind, 'kind', ApiFailure.unavailable)));

    status = 200;
    await Future.wait([for (var i = 0; i < 5; i++) loadOverview(api)]);
    expect(bootstraps, 2);
    expect(api.appAccountId, 'acct-token-a');
    await loadOverview(api);
    expect(bootstraps, 2);

    session = 'token-b';
    expect(await api.bootstrap(), 'acct-token-b');
    expect(bootstraps, 3);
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

  test('tabs that read the community and ride lists together share one request each; a later read asks again', () async {
    final seen = <String>[];
    var session = 'token-a';
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => session, client: MockClient((request) async {
      seen.add(request.url.path);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return switch (request.url.path) {
        '/v1/me/communities' => json({'communities': [{'id': community, 'name': 'Mountain Riders', 'role': 'Member'}], 'nextCursor': null}),
        _ => json({'role': 'Member', 'rides': [], 'nextCursor': null}),
      };
    }));
    final together = await Future.wait([api.communities(), api.communities(), api.communities()]);
    expect(together.map((page) => page.items.single.name).toSet(), {'Mountain Riders'});
    await Future.wait([api.rides(community), api.rides(community)]);
    expect(seen, ['/v1/me/communities', '/v1/communities/$community/rides']);

    // Pull to refresh is a new read, and another session never gets an answer meant for the last one.
    await api.communities();
    final first = api.communities();
    session = 'token-b';
    await Future.wait([first, api.communities()]);
    expect(seen.where((path) => path == '/v1/me/communities'), hasLength(4));
  });

  test('a failed shared read is not kept, so Retry asks again', () async {
    var calls = 0;
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      calls++;
      return calls == 1 ? json({'statusCode': 503}, 503) : json({'communities': [], 'nextCursor': null});
    }));
    await expectLater(api.communities(), throwsA(isA<ApiException>()));
    expect((await api.communities()).items, isEmpty);
    expect(calls, 2);
  });

  test('in development builds, no answer and a 503 name the call differently; other failures stay plain', () async {
    ApiClient failing(Future<http.Response> Function() answer) =>
        ApiClient(baseUrl: 'http://127.0.0.1:3000', tokenProvider: () => 'token', client: MockClient((_) => answer()));
    Future<ApiException> failure(ApiClient api) async {
      try {
        await api.login('test', 'password-123');
      } on ApiException catch (error) {
        return error;
      }
      fail('login did not fail');
    }

    final down = await failure(failing(() async => throw http.ClientException('Connection refused')));
    expect(down.kind, ApiFailure.network);
    expect(down.message, 'Groupify could not reach its service. Check your connection and that the API is running.\n'
        '[debug] POST /v1/auth/login to http://127.0.0.1:3000: no response (API down, or blocked by CORS)');

    final busy = await failure(failing(() async => json({'statusCode': 503}, 503)));
    expect(busy.kind, ApiFailure.unavailable);
    expect(busy.message, 'The Groupify service is temporarily unavailable. Please try again shortly.\n'
        '[debug] POST /v1/auth/login to http://127.0.0.1:3000: HTTP 503');
    expect(busy.message, isNot(contains('token')));

    final refused = await failure(failing(() async => json({'statusCode': 401}, 401)));
    expect(refused.message, 'Your session ended. Please sign in again.');
  });

  test('canonical instants always carry exactly milliseconds in UTC', () {
    expect(canonicalInstant(DateTime.utc(2099, 1, 1)), '2099-01-01T00:00:00.000Z');
    expect(canonicalInstant(DateTime.utc(2099, 1, 1, 0, 0, 0, 5, 999)), '2099-01-01T00:00:00.005Z');
  });
}
