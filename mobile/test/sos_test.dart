import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/sos.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const me = '33333333-3333-4333-8333-333333333333';
const rider = '44444444-4444-4444-8444-44444444abcd';
const mine = '66666666-6666-4666-8666-666666666666';
const theirs = '77777777-7777-4777-8777-777777777777';
const earlier = '88888888-8888-4888-8888-888888888888';
const base = '/v1/communities/$c/rides/$r';
const scope = '$me.$c.$r';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, Object?> record(String id, {String by = me, String? relation, Map<String, Object?>? location, bool resolved = false}) => {
  'id': id, 'rideId': r, 'triggeredBy': by, 'triggeredAt': '2026-12-15T10:00:00.000Z', 'state': resolved ? 'resolved' : 'active',
  'resolvedBy': resolved ? rider : null, 'resolvedAt': resolved ? '2026-12-15T10:05:00.000Z' : null,
  if (relation != null) ...{'viewerRelation': relation, 'location': location},
};

http.Response active(List<Map<String, Object?>> emergencies) => json({'rideId': r, 'emergencies': emergencies, 'nextCursor': null});

const point = {'latitude': 23.81, 'longitude': 90.41, 'accuracyM': 12, 'capturedAt': '2026-12-15T09:58:00.000Z'};

/// A memory store whose operations can be made to fail.
class TestStore extends MemorySosStore {
  bool failRead = false, failWrite = false, failRemove = false;

  @override
  Future<PendingSos?> read(String scope) => failRead ? Future.error(StateError('locked')) : super.read(scope);

  @override
  Future<void> write(String scope, PendingSos sos) => failWrite ? Future.error(StateError('locked')) : super.write(scope, sos);

  @override
  Future<void> remove(String scope) => failRemove ? Future.error(StateError('locked')) : super.remove(scope);
}

({ApiClient api, List<String> calls, List<Object?> bodies}) client(FutureOr<http.Response> Function(http.Request) handler) {
  final calls = <String>[];
  final bodies = <Object?>[];
  final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    calls.add('${request.method} ${request.url.path}');
    bodies.add(request.body.isEmpty ? null : jsonDecode(request.body));
    return handler(request);
  }));
  return (api: api, calls: calls, bodies: bodies);
}

int count(List<String> calls, String call) => calls.where((c) => c == call).length;

void main() {
  test('saves the SOS before sending it, clears it once recorded, and reports only what the server confirms', () async {
    final store = TestStore();
    PendingSos? savedWhenSent;
    var recorded = false;
    final server = client((request) async {
      switch ((request.method, request.url.path)) {
        case ('POST', '$base/emergencies'):
          savedWhenSent = await store.read(scope);
          recorded = true;
          return json({'emergency': record(mine), 'deliveryStatus': 'unconfirmed'});
        case ('GET', '$base/emergencies/active'):
          return active([if (recorded) record(mine, relation: 'trigger', location: point)]);
        case ('GET', '$base/emergencies/$mine/receipts'):
          return json({'emergencyId': mine, 'intendedRecipients': 3, 'foregroundAcknowledgedRecipients': 1});
      }
      return json({}, 404);
    });
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: store, interval: const Duration(hours: 1));
    await sos.start(me);
    await pumpEventQueue();
    expect(sos.phase, SosPhase.idle);
    expect(sos.loaded, isTrue);
    expect(sos.myActive, isFalse);

    expect(await sos.activate(), isTrue);
    expect(savedWhenSent, isNotNull);
    expect(server.bodies[server.calls.indexOf('POST $base/emergencies')], {'requestKey': savedWhenSent!.requestKey});
    expect(sos.phase, SosPhase.recorded);
    expect(sos.receipt!.id, mine);
    expect(sos.pending, isNull);
    expect(await store.read(scope), isNull);
    // Until a check lists it, the record from this session shows the SOS as active.
    expect(sos.myActive, isTrue);

    await pumpEventQueue();
    expect(sos.focused!.location!.accuracyM, 12);
    expect(sos.focusResolved, isFalse);
    expect(sos.focusReceipts, isNull, reason: 'counts are read only while the SOS screen is open');

    sos.watch();
    await pumpEventQueue();
    expect(sos.focusReceipts!.intended, 3);
    expect(sos.focusReceipts!.acknowledged, 1);
    sos.unwatch();
    expect(sos.focusReceipts, isNull);
    sos.dispose();
  });

  test('a try without a clear answer keeps the SOS saved and repeats it with the same key', () async {
    final store = TestStore();
    var posts = 0;
    final server = client((request) {
      if (request.method == 'POST') {
        posts++;
        if (posts == 1) throw http.ClientException('offline');
        return json({'emergency': record(mine), 'deliveryStatus': 'unconfirmed'});
      }
      return active(const []);
    });
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: store, interval: const Duration(milliseconds: 30));
    await sos.start(me);
    await sos.activate();
    expect(sos.phase, SosPhase.waiting);
    expect(sos.problem, 'No connection to the Groupify service.');
    expect(sos.unsent, isTrue);
    final saved = await store.read(scope);
    expect(saved, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(posts, 2);
    final keys = [for (var i = 0; i < server.calls.length; i++) if (server.calls[i] == 'POST $base/emergencies') server.bodies[i]];
    expect(keys, [{'requestKey': saved!.requestKey}, {'requestKey': saved.requestKey}]);
    expect(sos.phase, SosPhase.recorded);
    expect(await store.read(scope), isNull);
    sos.dispose();
  });

  test('a refusal stops automatic tries and leaves the rider to try again or stop sending', () async {
    final store = TestStore();
    final server = client((request) =>
        request.method == 'POST' ? json({'message': 'Active ride access is unavailable'}, 409) : active(const []));
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: store, interval: const Duration(milliseconds: 20));
    await sos.start(me);
    await sos.activate();
    expect(sos.phase, SosPhase.refused);
    expect(sos.problem, 'The server did not record it because the ride is no longer active.');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(count(server.calls, 'POST $base/emergencies'), 1);
    expect(await store.read(scope), isNotNull);

    // A manual try reuses the key; the server refuses it again.
    await sos.tryNow();
    expect(count(server.calls, 'POST $base/emergencies'), 2);
    expect(server.bodies.last, server.bodies[server.calls.indexOf('POST $base/emergencies')]);
    expect(sos.phase, SosPhase.refused);

    await sos.stopSending();
    expect(sos.phase, SosPhase.idle);
    expect(sos.pending, isNull);
    expect(await store.read(scope), isNull);
    sos.dispose();
  });

  test('an SOS that cannot be saved is not sent, and a store that cannot be read turns SOS off', () async {
    final store = TestStore()..failWrite = true;
    final server = client((_) => active(const []));
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: store, interval: const Duration(hours: 1));
    await sos.start(me);
    expect(await sos.activate(), isFalse);
    expect(sos.phase, SosPhase.notSaved);
    expect(server.calls.where((call) => call.startsWith('POST')), isEmpty);
    sos.dispose();

    final locked = TestStore()..failRead = true;
    final other = SosController(api: server.api, communityId: c, rideId: r, store: locked, interval: const Duration(hours: 1));
    await other.start(me);
    expect(other.phase, SosPhase.unavailable);
    expect(await other.activate(), isFalse);
    other.dispose();
  });

  test('a saved SOS is sent with its original key when the ride screen opens again', () async {
    final store = TestStore();
    final saved = PendingSos(requestKey: '99999999-9999-4999-8999-999999999999', createdAt: DateTime.utc(2026, 12, 15, 9, 59));
    await store.write(scope, saved);
    final server = client((request) => request.method == 'POST'
        ? json({'emergency': record(mine), 'deliveryStatus': 'unconfirmed'})
        : active([record(mine, relation: 'trigger')]));
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: store, interval: const Duration(hours: 1));
    await sos.start(me);
    await pumpEventQueue();
    expect(server.bodies[server.calls.indexOf('POST $base/emergencies')], {'requestKey': saved.requestKey});
    expect(sos.phase, SosPhase.recorded);
    expect(await store.read(scope), isNull);
    expect(sos.mine.single.id, mine);
    sos.dispose();
  });

  test('a recorded SOS that cannot be cleared from the phone is reported and stays saved for the next open', () async {
    final store = TestStore();
    final server = client((request) => request.method == 'POST'
        ? json({'emergency': record(mine), 'deliveryStatus': 'unconfirmed'})
        : active(const []));
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: store, interval: const Duration(hours: 1));
    await sos.start(me);
    store.failRemove = true;
    await sos.activate();
    expect(sos.phase, SosPhase.recorded);
    expect(sos.cleanupFailed, isTrue);
    expect(await store.read(scope), isNotNull);
    sos.dispose();
  });

  test('other riders\' SOS: acknowledged once when meant for this rider, cleared when paused or when a check fails', () async {
    var fail = false;
    final server = client((request) {
      if (request.method == 'POST') return json({'emergencyIds': (jsonDecode(request.body) as Map)['emergencyIds']});
      if (fail) return json({}, 500);
      return active([
        record(theirs, by: rider, relation: 'recipient', location: point),
        record(earlier, by: rider, relation: 'other'),
      ]);
    });
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: TestStore(), interval: const Duration(hours: 1));
    await sos.start(me);
    await pumpEventQueue();
    expect(sos.others.map((e) => e.id), [theirs, earlier]);
    expect(sos.mine, isEmpty);
    expect(server.bodies.last, {'emergencyIds': [theirs]});

    await sos.refreshStatus();
    expect(count(server.calls, 'POST $base/emergencies/receipts'), 1);

    sos.pause();
    expect(sos.emergencies, isEmpty);
    expect(sos.loaded, isFalse);
    sos.resume();
    await pumpEventQueue();
    expect(sos.emergencies, hasLength(2));

    fail = true;
    await sos.refreshStatus();
    expect(sos.emergencies, isEmpty);
    expect(sos.statusError, isNotNull);
    sos.dispose();
  });

  test('an unconfirmed resolution needs a fresh check before another try', () async {
    var resolveTries = 0;
    var resolved = false;
    final server = client((request) {
      if (request.url.path.endsWith('/resolve')) {
        resolveTries++;
        if (resolveTries == 1) throw http.ClientException('offline');
        resolved = true;
        return json(record(theirs, by: rider, resolved: true));
      }
      return active([if (!resolved) record(theirs, by: rider, relation: 'recipient')]);
    });
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: TestStore(), interval: const Duration(hours: 1));
    await sos.start(me);
    await pumpEventQueue();
    await sos.resolve(theirs);
    expect(sos.resolveProblem, contains('did not confirm'));
    expect(sos.canResolve(theirs), isFalse);
    expect(sos.others, hasLength(1));

    await sos.refreshStatus();
    expect(sos.canResolve(theirs), isTrue);
    await sos.resolve(theirs);
    expect(server.bodies[server.calls.lastIndexOf('POST $base/emergencies/$theirs/resolve')], <String, Object?>{});
    expect(server.calls.where((call) => call.endsWith('/resolve')), hasLength(2));
    expect(sos.others, isEmpty);
    sos.dispose();
  });

  test('the SOS on the SOS screen counts as resolved once a later check no longer lists it', () async {
    var listed = true;
    final server = client((request) => request.method == 'POST'
        ? json({'emergency': record(mine), 'deliveryStatus': 'unconfirmed'})
        : active([if (listed) record(mine, relation: 'trigger')]));
    final sos = SosController(api: server.api, communityId: c, rideId: r, store: TestStore(), interval: const Duration(hours: 1));
    await sos.start(me);
    await sos.activate();
    await pumpEventQueue();
    expect(sos.focusResolved, isFalse);
    listed = false;
    await sos.refreshStatus();
    expect(sos.focusResolved, isTrue);
    expect(sos.myActive, isFalse);
    sos.dispose();
  });

  test('SOS answers are checked before they are believed', () async {
    final server = client((request) => switch (request.url.path) {
      '$base/emergencies' => json({'emergency': record(mine), 'deliveryStatus': 'delivered'}),
      '$base/emergencies/$mine/receipts' => json({'emergencyId': mine, 'intendedRecipients': 1, 'foregroundAcknowledgedRecipients': 2}),
      _ => active([record(mine)]),
    });
    final failures = <ApiFailure>[];
    for (final call in <Future<Object?> Function()>[
      () => server.api.activateEmergency(c, r, 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
      () => server.api.emergencyReceipts(c, r, mine),
      // An active-status record must say how the viewer relates to it.
      () => server.api.activeEmergencies(c, r),
    ]) {
      try {
        await call();
      } on ApiException catch (error) {
        failures.add(error.kind);
      }
    }
    expect(failures, [ApiFailure.protocol, ApiFailure.protocol, ApiFailure.protocol]);

    final parsed = EmergencyRecord.fromJson(record(theirs, by: rider, relation: 'recipient', location: point));
    expect(parsed.relation, EmergencyRelation.recipient);
    expect(parsed.location!.point.latitude, 23.81);
    expect(() => EmergencyRecord.fromJson({...record(mine), 'state': 'resolved'}), throwsFormatException);
  });

  test('a pending SOS is stored as its key and time only', () {
    final sos = PendingSos(requestKey: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', createdAt: DateTime.utc(2026, 12, 15, 10));
    expect(jsonDecode(sos.encode()), {'requestKey': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'createdAt': '2026-12-15T10:00:00.000Z'});
    expect(PendingSos.decode(sos.encode())!.requestKey, sos.requestKey);
    expect(PendingSos.decode('{"requestKey":"nope","createdAt":"2026-12-15T10:00:00.000Z"}'), isNull);
    expect(PendingSos.decode('{"requestKey":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","createdAt":"2026-12-15T10:00:00.000Z","lat":1}'), isNull);
    expect(PendingSos.decode('not json'), isNull);
  });
}
