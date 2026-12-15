import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/location_sharing.dart';
import 'package:groupify/live/navigation.dart';
import 'package:groupify/live/ride_chat.dart';
import 'package:groupify/live/rider_positions.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const me = '33333333-3333-4333-8333-333333333333';
const rider = '44444444-4444-4444-8444-44444444abcd';
const rider2 = '55555555-5555-4555-8555-555555555555';
const base = '/v1/communities/$c/rides/$r';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

class FakeSource implements PositionSource {
  FakeSource(this.permission);
  PermissionResult permission;
  final fixes = StreamController<Fix>.broadcast();
  int requests = 0;
  final currents = <Fix>[];
  Fix Function()? now;

  @override
  Future<PermissionResult> requestPermission() async {
    requests++;
    return permission;
  }

  @override
  Stream<Fix> watch() => fixes.stream;

  @override
  Future<Fix> current() async {
    final fix = now!();
    currents.add(fix);
    return fix;
  }
}

/// Records every request and answers it with [handler].
({ApiClient api, List<String> calls, List<Object?> bodies}) client(FutureOr<http.Response> Function(http.Request) handler) {
  final calls = <String>[];
  final bodies = <Object?>[];
  final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    calls.add('${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}');
    bodies.add(request.body.isEmpty ? null : jsonDecode(request.body));
    return handler(request);
  }));
  return (api: api, calls: calls, bodies: bodies);
}

http.Response consent(http.Request request) =>
    json({'rideId': r, 'communityId': c, 'consented': (jsonDecode(request.body) as Map)['consented']});

Map<String, Object?> chat(String id, int sequence, String relation, {String kind = 'text', String sender = rider}) => {
  'id': id, 'sequence': '$sequence', 'senderAccountId': relation == 'sender' ? me : sender, 'kind': kind,
  'viewerRelation': relation, 'body': 'Message $sequence', 'createdAt': '2026-12-15T10:00:0$sequence.000Z',
};

void main() {
  group('location sharing', () {
    test('a refused permission sends nothing and grants no consent', () async {
      final server = client((_) => json({}, 500));
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: FakeSource(PermissionResult.denied));
      await sharing.start();
      expect(sharing.phase, SharingPhase.denied);
      expect(sharing.problem, contains('nothing was shared'));
      expect(server.calls, isEmpty);
      sharing.dispose();
      expect(server.calls, isEmpty);
    });

    test('grants consent, then sends one point at a time and counts only movement beyond the uncertainty', () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      final uploads = <Completer<http.Response>>[];
      final server = client((request) {
        if (request.url.path.endsWith('/location-consent')) return consent(request);
        final completer = Completer<http.Response>();
        uploads.add(completer);
        return completer.future;
      });
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, clock: () => now);

      await sharing.start();
      expect(sharing.phase, SharingPhase.waitingForFix);
      expect(server.calls, ['PUT $base/location-consent']);
      expect(server.bodies, [{'consented': true}]);

      // Readings from before the grant (plus its margin) and very coarse readings are not sent.
      source.fixes.add(Fix(latitude: 23.81, longitude: 90.41, accuracyM: 5, capturedAt: now.subtract(const Duration(seconds: 1))));
      source.fixes.add(Fix(latitude: 23.81, longitude: 90.41, accuracyM: 1500, capturedAt: now.add(const Duration(seconds: 3))));
      await pumpEventQueue();
      expect(uploads, isEmpty);

      now = now.add(const Duration(seconds: 10));
      source.fixes.add(Fix(latitude: 23.81030049, longitude: 90.4125, accuracyM: 8.004, capturedAt: now));
      await pumpEventQueue();
      expect(uploads, hasLength(1));
      expect(sharing.phase, SharingPhase.waitingForFix);
      expect(sharing.lastFix, isNotNull);
      final first = server.bodies.last as Map;
      expect(first['capturedAt'], '2026-12-15T10:00:10.000Z');
      expect(first['latitude'], 23.8103);
      expect(first['accuracyM'], 8.0);
      expect(first['sampleId'], matches(RegExp(r'^[0-9a-f-]{36}$')));

      // Two readings arrive while the first is in flight: only the latest one is sent next.
      source.fixes.add(Fix(latitude: 23.815, longitude: 90.4125, accuracyM: 8, capturedAt: now.add(const Duration(seconds: 1))));
      source.fixes.add(Fix(latitude: 23.8203, longitude: 90.4125, accuracyM: 8, capturedAt: now.add(const Duration(seconds: 2))));
      await pumpEventQueue();
      expect(uploads, hasLength(1));
      uploads[0].complete(json({'sampleId': first['sampleId'], 'receivedAt': '2026-12-15T10:00:11.000Z'}));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.sharing);
      expect(uploads, hasLength(2));
      expect((server.bodies.last as Map)['latitude'], 23.8203);
      uploads[1].complete(json({'sampleId': 'x', 'receivedAt': '2026-12-15T10:00:13.000Z'}));
      await pumpEventQueue();
      expect(sharing.coveredKm, closeTo(1.112, 0.01));

      // A 5 m wobble with 8 m accuracy is not movement.
      source.fixes.add(Fix(latitude: 23.82034, longitude: 90.4125, accuracyM: 8, capturedAt: now.add(const Duration(seconds: 20))));
      await pumpEventQueue();
      uploads[2].complete(json({'sampleId': 'y', 'receivedAt': '2026-12-15T10:00:31.000Z'}));
      await pumpEventQueue();
      expect(sharing.coveredKm, closeTo(1.112, 0.01));
      expect(sharing.trails.single, hasLength(3));

      // A failed upload stops collection and withdraws consent instead of claiming to share.
      source.fixes.add(Fix(latitude: 23.83, longitude: 90.4125, accuracyM: 8, capturedAt: now.add(const Duration(seconds: 30))));
      await pumpEventQueue();
      uploads[3].complete(json({'statusCode': 503}, 503));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.failed);
      expect(sharing.problem, contains('could not be sent'));
      expect(server.calls.last, 'PUT $base/location-consent');
      expect(server.bodies.last, {'consented': false});
      expect(source.fixes.hasListener, isFalse);
      sharing.dispose();
    });

    test('a first reading from inside the grant margin is replaced by a fresh one', () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      final server = client((request) => request.url.path.endsWith('/location-consent') ? consent(request)
          : json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'], 'receivedAt': '2026-12-15T10:00:06.000Z'}));
      final source = FakeSource(PermissionResult.granted)
        ..now = () => Fix(latitude: 23.81, longitude: 90.41, accuracyM: 7, capturedAt: now);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, clock: () => now);
      await sharing.start();
      // The device delivers a reading taken one second after the grant, but only at +5 s.
      now = now.add(const Duration(seconds: 5));
      source.fixes.add(Fix(latitude: 23.81, longitude: 90.41, accuracyM: 7, capturedAt: now.subtract(const Duration(seconds: 4))));
      await pumpEventQueue();
      expect(source.currents, hasLength(1));
      expect(server.calls.last, 'POST $base/location-samples');
      expect((server.bodies.last as Map)['capturedAt'], '2026-12-15T10:00:05.000Z');
      expect(sharing.phase, SharingPhase.sharing);
      sharing.dispose();
    });

    test('an old cached reading is skipped without asking the device again and again', () async {
      final start = DateTime.utc(2026, 12, 15, 10);
      final server = client(consent);
      final source = FakeSource(PermissionResult.granted)
        ..now = () => Fix(latitude: 23.81, longitude: 90.41, accuracyM: 7, capturedAt: start.subtract(const Duration(minutes: 5)));
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source,
        clock: () => start.add(const Duration(seconds: 5)));
      await sharing.start();
      source.fixes.add(Fix(latitude: 23.81, longitude: 90.41, accuracyM: 7, capturedAt: start.subtract(const Duration(minutes: 5))));
      await pumpEventQueue();
      expect(source.currents, isEmpty);
      expect(sharing.phase, SharingPhase.waitingForFix);
      expect(server.calls, ['PUT $base/location-consent']);
      sharing.dispose();
    });

    test('an unconfirmed revocation is reported and can be retried', () async {
      var revokeFails = true;
      final server = client((request) {
        final consented = (jsonDecode(request.body) as Map)['consented'] as bool;
        if (!consented && revokeFails) return json({'statusCode': 503}, 503);
        return consent(request);
      });
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source);
      await sharing.start();
      await sharing.stop();
      expect(sharing.phase, SharingPhase.revokeUncertain);
      expect(sharing.problem, contains('did not confirm'));
      expect(source.fixes.hasListener, isFalse);
      revokeFails = false;
      await sharing.confirmStop();
      expect(sharing.phase, SharingPhase.off);
      expect(server.bodies.last, {'consented': false});
      sharing.dispose();
    });

    test('closing the screen withdraws consent', () async {
      final server = client(consent);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: FakeSource(PermissionResult.granted));
      await sharing.start();
      sharing.dispose();
      await pumpEventQueue();
      expect(server.bodies, [{'consented': true}, {'consented': false}]);
    });
  });

  group('rider positions', () {
    test('load every page only after the rider asks, and leave the rider out of the others', () async {
      final server = client((request) => request.url.queryParameters['after'] == null
          ? json({'rideId': r, 'communityId': c, 'nextCursor': rider, 'locations': [
              {'accountId': me, 'latitude': 23.81, 'longitude': 90.41, 'accuracyM': 5, 'capturedAt': '2026-12-15T10:00:00.000Z',
               'receivedAt': '2026-12-15T10:00:01.000Z'},
              {'accountId': rider, 'latitude': 23.82, 'longitude': 90.42, 'accuracyM': 12, 'capturedAt': '2026-12-15T10:00:00.000Z',
               'receivedAt': '2026-12-15T10:00:01.000Z'},
            ]})
          : json({'rideId': r, 'communityId': c, 'nextCursor': null, 'locations': [
              {'accountId': rider2, 'latitude': 23.83, 'longitude': 90.43, 'accuracyM': 30, 'capturedAt': '2026-12-15T09:50:00.000Z',
               'receivedAt': '2026-12-15T09:50:01.000Z'},
            ]}));
      final positions = RiderPositions(api: server.api, communityId: c, rideId: r, clock: () => DateTime.utc(2026, 12, 15, 10, 1));
      expect(server.calls, isEmpty);
      await positions.show();
      expect(server.calls, ['GET $base/locations', 'GET $base/locations?after=$rider']);
      expect(positions.others(me).map((l) => l.accountId), [rider, rider2]);
      expect(positions.isLive(positions.locations[1]), isTrue);
      expect(positions.isLive(positions.locations[2]), isFalse);
      positions.hide();
      expect(positions.locations, isEmpty);
      expect(positions.visible, isFalse);
      positions.dispose();
    });

    test('a failed refresh clears what was shown', () async {
      var fail = false;
      final server = client((_) => fail ? json({'statusCode': 409}, 409) : json({'rideId': r, 'communityId': c, 'nextCursor': null,
        'locations': [{'accountId': rider, 'latitude': 23.82, 'longitude': 90.42, 'accuracyM': 12,
          'capturedAt': '2026-12-15T10:00:00.000Z', 'receivedAt': '2026-12-15T10:00:01.000Z'}]}));
      final positions = RiderPositions(api: server.api, communityId: c, rideId: r);
      await positions.show();
      expect(positions.locations, hasLength(1));
      fail = true;
      await positions.refresh();
      expect(positions.locations, isEmpty);
      expect(positions.refreshedAt, isNull);
      expect(positions.error?.kind, ApiFailure.conflict);
      positions.dispose();
    });
  });

  group('ride chat', () {
    test('acknowledges delivery only for messages sent to this rider, and read only when asked', () async {
      final server = client((request) => request.method == 'GET'
          ? json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': [
              chat('a1111111-1111-4111-8111-111111111111', 1, 'recipient'),
              chat('a2222222-2222-4222-8222-222222222222', 2, 'sender'),
              chat('a3333333-3333-4333-8333-333333333333', 3, 'other', kind: 'announcement'),
            ]})
          : json({'updated': 1}));
      final room = RideChat(api: server.api, communityId: c, rideId: r);
      expect(server.calls, isEmpty);
      room.openChat();
      await pumpEventQueue();
      expect(room.messages.map((m) => m.relation), [ChatRelation.recipient, ChatRelation.sender, ChatRelation.other]);
      expect(room.messages.last.announcement, isTrue);
      expect(server.calls, ['GET $base/messages?latest=1', 'POST $base/messages/receipts']);
      expect(server.bodies.last, {'messageIds': ['a1111111-1111-4111-8111-111111111111'], 'status': 'delivered'});

      await room.refresh();
      expect(server.calls.where((call) => call.endsWith('/receipts')), hasLength(1));
      expect(room.unread, hasLength(1));
      await room.markDisplayedRead();
      expect(server.bodies.last, {'messageIds': ['a1111111-1111-4111-8111-111111111111'], 'status': 'read'});
      expect(room.unread, isEmpty);

      room.close();
      expect(room.messages, isEmpty);
      room.dispose();
    });

    test('an unclear send keeps its key and text for the retry; a refused one goes back to the composer', () async {
      var attempt = 0;
      final server = client((request) {
        if (request.method == 'GET') return json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []});
        attempt++;
        if (attempt == 1) throw Exception('connection reset');
        if (attempt == 3) return json({'statusCode': 403}, 403);
        final body = jsonDecode(request.body) as Map;
        return json({'message': {...chat('b1111111-1111-4111-8111-111111111111', 4, 'sender'), 'body': body['text']}});
      });
      final room = RideChat(api: server.api, communityId: c, rideId: r);
      room.openChat();
      await pumpEventQueue();

      await room.send('On my way');
      expect(room.pending?.problem, startsWith('Not confirmed.'));
      final key = (server.bodies.last as Map)['requestKey'];
      await room.retry();
      expect(server.bodies.last, {'requestKey': key, 'text': 'On my way'});
      expect(room.pending, isNull);
      expect(room.messages.single.body, 'On my way');

      await room.send('Regroup at the fuel stop', announcement: true);
      expect(server.calls.last, 'POST $base/messages/announcements');
      expect(room.pending, isNull);
      expect(room.returned?.text, 'Regroup at the fuel stop');
      expect(room.returned?.problem, contains('Only the ride Leader'));
      room.dispose();
    });

    test('chat text follows the server rules', () {
      expect(chatText('  '), isNull);
      expect(chatText('a' * 2001), isNull);
      expect(chatText('bell\u0007'), isNull);
      expect(chatText('line one\r\nline two'), 'line one\nline two');
      expect(chatText('tab\tand emoji 🏍️'), 'tab\tand emoji 🏍️');
    });
  });

  group('navigation', () {
    const stops = [RidePoint(23.80, 90.40), RidePoint(23.90, 90.40), RidePoint(24.00, 90.40)];

    test('the next stop is the end of the closest straight leg', () {
      expect(nextStop(const RidePoint(23.75, 90.40), stops)?.index, 0);
      expect(nextStop(const RidePoint(23.75, 90.40), stops)!.km, closeTo(5.56, 0.05));
      expect(nextStop(const RidePoint(23.85, 90.401), stops)?.index, 1);
      // Within 150 m of a breakpoint, the one after it is next.
      expect(nextStop(const RidePoint(23.8995, 90.40), stops)?.index, 2);
      expect(nextStop(const RidePoint(24.05, 90.40), stops)?.index, 2);
      expect(nextStop(const RidePoint(23.85, 90.40), const [RidePoint(24.0, 90.4)])?.index, 0);
      expect(nextStop(const RidePoint(23.85, 90.40), const []), isNull);
    });

    test('names stops and formats live times', () {
      final route = RoutePlan(revision: 1, destination: stops.last, breakpoints: stops.sublist(0, 2));
      expect(stopName(route, 1), 'Breakpoint\u00A02');
      expect(stopName(route, 2), 'Destination');
      final now = DateTime(2026, 12, 15, 10);
      expect(agoShort(now.subtract(const Duration(seconds: 3)), now), 'just now');
      expect(agoShort(now.subtract(const Duration(seconds: 42)), now), '42\u00A0s ago');
      expect(agoShort(now.subtract(const Duration(minutes: 6)), now), '6\u00A0min ago');
      expect(accuracy(12.4), '±12\u00A0m');
      expect(riderLabel(rider), 'Rider ·abcd');
    });
  });
}
