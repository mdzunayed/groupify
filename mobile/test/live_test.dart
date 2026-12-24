import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/adaptive_location.dart';
import 'package:groupify/live/chat_queue.dart';
import 'package:groupify/live/location_queue.dart';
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

  /// Like Android, where sharing carries on in the background (ADR-080).
  @override
  bool background = false;
  final fixes = StreamController<Fix>.broadcast();
  int requests = 0;
  final currents = <Fix>[];
  Fix Function()? now;

  @override
  Future<PermissionResult> requestPermission() async {
    requests++;
    return permission;
  }

  /// Whether each watch asked for the battery-saving profile.
  final watched = <bool>[];

  @override
  Stream<Fix> watch({bool saving = false}) {
    watched.add(saving);
    return fixes.stream;
  }

  @override
  Future<Fix> current() async {
    final fix = now!();
    currents.add(fix);
    return fix;
  }
}

/// Like the device plugin: delivers readings synchronously, and hands back the same stream, with the settings it was made
/// with, while anyone still listens to it.
class DeviceLikeSource extends FakeSource {
  DeviceLikeSource() : super(PermissionResult.granted);
  final device = StreamController<Fix>.broadcast(sync: true);
  final created = <bool>[];
  Stream<Fix>? _shared;

  @override
  Stream<Fix> watch({bool saving = false}) {
    watched.add(saving);
    return _shared ??= () {
      created.add(saving);
      return device.stream.asBroadcastStream(onCancel: (subscription) {
        subscription.cancel();
        _shared = null;
      });
    }();
  }
}

/// Keeps unsent chat messages in memory, and can fail like a phone whose encrypted storage is unavailable.
class TestChatQueue extends MemoryChatQueue {
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<List<ChatDraft>> read(String scope) async {
    if (failReads) throw Exception('keystore unavailable');
    return super.read(scope);
  }

  @override
  Future<void> write(String scope, List<ChatDraft> drafts) async {
    if (failWrites) throw Exception('keystore unavailable');
    await super.write(scope, drafts);
  }
}

const chatScope = 'acct.$c.$r';

/// Holds each write until the test lets it finish or fail, like slow encrypted storage.
class HeldChatQueue extends TestChatQueue {
  bool hold = false;
  final List<Completer<bool>> held = [];

  @override
  Future<void> write(String scope, List<ChatDraft> drafts) async {
    if (hold) {
      final done = Completer<bool>();
      held.add(done);
      if (!await done.future) throw Exception('keystore unavailable');
    }
    await super.write(scope, drafts);
  }
}

/// Keeps waiting locations in memory, and can fail like a phone whose encrypted storage is unavailable.
class TestQueue extends MemoryLocationQueue {
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<List<QueuedPoint>> read(String scope) async {
    if (failReads) throw Exception('keystore unavailable');
    return super.read(scope);
  }

  @override
  Future<void> write(String scope, List<QueuedPoint> points) async {
    if (failWrites) throw Exception('keystore unavailable');
    await super.write(scope, points);
  }
}

const scope = 'acct.$c.$r';
const idA = 'a1111111-1111-4111-8111-111111111111';
const idB = 'b2222222-2222-4222-9222-222222222222';
const idD = 'd4444444-4444-4444-a444-444444444444';

QueuedPoint saved(String id, DateTime at, double latitude) =>
    QueuedPoint(sampleId: id, capturedAt: at, latitude: latitude, longitude: 90.41, accuracyM: 6);

Fix fixAt(DateTime at, {double latitude = 23.81, double accuracy = 6, double? speed}) =>
    Fix(latitude: latitude, longitude: 90.41, accuracyM: accuracy, capturedAt: at, speedMps: speed);

http.Response receipt(http.Request request) =>
    json({'sampleId': (jsonDecode(request.body) as Map)['sampleId'], 'receivedAt': '2026-12-15T10:00:30.000Z'});

bool isSample(String call) => call.endsWith('/location-samples');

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
    test('a refused permission sends nothing, grants no consent and deletes locations left on the phone', () async {
      final queue = TestQueue();
      await queue.write(scope, [saved(idA, DateTime.utc(2026, 12, 15, 9, 59), 23.81)]);
      final server = client((_) => json({}, 500));
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: FakeSource(PermissionResult.denied),
        identity: 'acct', queue: queue);
      await sharing.start();
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.denied);
      expect(sharing.problem, contains('nothing was shared'));
      expect(server.calls, isEmpty);
      expect(await queue.read(scope), isEmpty);
      sharing.dispose();
      expect(server.calls, isEmpty);
    });

    test('saves each location before sending it, sends them oldest first, and counts only movement beyond the uncertainty',
        () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      final queue = TestQueue();
      final uploads = <Completer<http.Response>>[];
      final savedWhenSent = <bool>[];
      final server = client((request) async {
        if (request.url.path.endsWith('/location-consent')) return consent(request);
        final id = (jsonDecode(request.body) as Map)['sampleId'];
        savedWhenSent.add((await queue.read(scope)).any((point) => point.sampleId == id));
        final completer = Completer<http.Response>();
        uploads.add(completer);
        return completer.future;
      });
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, identity: 'acct', queue: queue,
        clock: () => now);

      await sharing.start();
      expect(sharing.phase, SharingPhase.waitingForFix);
      // Nothing was saved from an earlier session, so consent is not looked up first.
      expect(server.calls, ['PUT $base/location-consent']);
      expect(server.bodies, [{'consented': true}]);
      expect(source.watched, [false]);

      // Readings from before the grant (plus its margin) and very coarse readings are not sent.
      source.fixes.add(fixAt(now.subtract(const Duration(seconds: 1))));
      source.fixes.add(fixAt(now.add(const Duration(seconds: 3)), accuracy: 1500));
      await pumpEventQueue();
      expect(uploads, isEmpty);

      now = now.add(const Duration(seconds: 10));
      source.fixes.add(Fix(latitude: 23.81030049, longitude: 90.4125, accuracyM: 8.004, capturedAt: now));
      await pumpEventQueue();
      expect(uploads, hasLength(1));
      expect(savedWhenSent, [true]);
      expect(sharing.phase, SharingPhase.waitingForFix);
      expect(sharing.lastFix, isNotNull);
      final first = server.bodies.last as Map;
      expect(first['capturedAt'], '2026-12-15T10:00:10.000Z');
      expect(first['latitude'], 23.8103);
      expect(first['accuracyM'], 8.0);
      expect(first['sampleId'], matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));

      // A reading one second later is shown but not sent; one 9 s later waits behind the one in flight.
      now = now.add(const Duration(seconds: 1));
      source.fixes.add(Fix(latitude: 23.815, longitude: 90.4125, accuracyM: 8, capturedAt: now));
      await pumpEventQueue();
      expect(sharing.lastFix!.latitude, 23.815);
      expect(sharing.waiting, 1);
      now = now.add(const Duration(seconds: 8));
      source.fixes.add(Fix(latitude: 23.8203, longitude: 90.4125, accuracyM: 8, capturedAt: now));
      await pumpEventQueue();
      expect(uploads, hasLength(1));
      expect(sharing.waiting, 2);
      expect(await queue.read(scope), hasLength(2));

      uploads[0].complete(json({'sampleId': first['sampleId'], 'receivedAt': '2026-12-15T10:00:11.000Z'}));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.sharing);
      expect(sharing.lastReceivedAt, DateTime.utc(2026, 12, 15, 10, 0, 11).toLocal());
      expect(uploads, hasLength(2));
      expect(savedWhenSent, [true, true]);
      expect((server.bodies.last as Map)['latitude'], 23.8203);
      expect(sharing.waiting, 1);
      uploads[1].complete(json({'sampleId': 'x', 'receivedAt': '2026-12-15T10:00:20.000Z'}));
      await pumpEventQueue();
      expect(sharing.coveredKm, closeTo(1.112, 0.01));
      expect(sharing.waiting, 0);
      expect(await queue.read(scope), isEmpty);

      // A 5 m wobble with 8 m accuracy is not movement.
      now = now.add(const Duration(seconds: 11));
      source.fixes.add(Fix(latitude: 23.82034, longitude: 90.4125, accuracyM: 8, capturedAt: now));
      await pumpEventQueue();
      uploads[2].complete(json({'sampleId': 'y', 'receivedAt': '2026-12-15T10:00:31.000Z'}));
      await pumpEventQueue();
      expect(sharing.coveredKm, closeTo(1.112, 0.01));
      expect(sharing.trails.single, hasLength(3));

      // A refused location stops collection, deletes what waits and withdraws consent instead of claiming to share.
      now = now.add(const Duration(seconds: 10));
      source.fixes.add(Fix(latitude: 23.83, longitude: 90.4125, accuracyM: 8, capturedAt: now));
      await pumpEventQueue();
      uploads[3].complete(json({'statusCode': 403}, 403));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.failed);
      expect(sharing.problem, contains('could not be sent'));
      expect(server.calls.last, 'PUT $base/location-consent');
      expect(server.bodies.last, {'consented': false});
      expect(source.fixes.hasListener, isFalse);
      expect(await queue.read(scope), isEmpty);
      sharing.dispose();
    });

    test('a lost connection pauses the watch, keeps the waiting location and carries on once it is sent', () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      var offline = true;
      final queue = TestQueue();
      final server = client((request) {
        if (request.url.path.endsWith('/location-consent')) return consent(request);
        if (offline) throw http.ClientException('offline');
        return receipt(request);
      });
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, identity: 'acct', queue: queue,
        clock: () => now, tick: const Duration(milliseconds: 10));
      await sharing.start();
      now = now.add(const Duration(seconds: 10));
      source.fixes.add(fixAt(now));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.paused);
      expect(sharing.active, isTrue);
      expect(sharing.waiting, 1);
      expect(source.fixes.hasListener, isFalse);
      final id = (server.bodies.last as Map)['sampleId'];
      expect((await queue.read(scope)).single.sampleId, id);

      // Tried again at every check, and at once on request.
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final attempts = server.calls.where(isSample).length;
      expect(attempts, greaterThan(1));
      await sharing.retryNow();
      expect(server.calls.where(isSample).length, greaterThan(attempts));
      expect(sharing.phase, SharingPhase.paused);

      offline = false;
      now = now.add(const Duration(minutes: 1));
      await sharing.retryNow();
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.sharing);
      expect(sharing.waiting, 0);
      expect(await queue.read(scope), isEmpty);
      // Every attempt carried the same sample id, so the server keeps one copy.
      expect({for (var i = 0; i < server.calls.length; i++) if (isSample(server.calls[i])) (server.bodies[i] as Map)['sampleId']}, {id});
      // The watch is back, at full accuracy.
      expect(source.fixes.hasListener, isTrue);
      expect(source.watched, [false, false]);
      sharing.dispose();
    });

    test('a watch that runs in the background is kept through an outage and its readings wait', () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      var offline = true;
      final server = client((request) {
        if (request.url.path.endsWith('/location-consent')) return consent(request);
        if (offline) throw http.ClientException('offline');
        return receipt(request);
      });
      final source = FakeSource(PermissionResult.granted)..background = true;
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, clock: () => now,
        tick: const Duration(milliseconds: 10));
      await sharing.start();
      sharing.enterBackground();
      now = now.add(const Duration(seconds: 10));
      source.fixes.add(fixAt(now));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.paused);
      // Android could not start the location service again from the background, so the watch stays.
      expect(source.fixes.hasListener, isTrue);
      now = now.add(const Duration(seconds: 10));
      source.fixes.add(fixAt(now, latitude: 23.9));
      await pumpEventQueue();
      expect(sharing.waiting, 1, reason: 'readings during an outage are not queued');

      offline = false;
      now = now.add(const Duration(seconds: 20));
      await sharing.retryNow();
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.sharing);
      expect(source.watched, [false], reason: 'the same watch carries on');
      sharing.dispose();
    });

    test('in the background the watch keeps its profile; back on screen it catches up', () async {
      final start = DateTime.utc(2026, 12, 15, 10);
      var now = start;
      final server = client((request) => request.url.path.endsWith('/location-consent') ? consent(request) : receipt(request));
      final source = FakeSource(PermissionResult.granted)..background = true;
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, clock: () => now,
        tick: const Duration(milliseconds: 10));
      int sent() => server.calls.where(isSample).length;
      Future<void> reading(int seconds, double speed) async {
        now = start.add(Duration(seconds: seconds));
        source.fixes.add(fixAt(now, speed: speed));
        await pumpEventQueue();
      }

      await sharing.start();
      sharing.enterBackground();
      for (final seconds in [10, 20, 30, 40, 50, 60, 70, 80]) {
        await reading(seconds, 0);
      }
      // Standing still: the points sent are spaced out as when saving, but the device watch is not restarted.
      expect(sharing.saving, isTrue);
      expect(source.watched, [false]);
      expect(sent(), 3);
      await reading(90, 0);
      expect(sent(), 4);

      // Back on screen, the watch switches to the saving profile.
      sharing.enterForeground();
      await pumpEventQueue();
      expect(source.watched, [false, true]);

      // A periodic movement check in the background does not restart the watch either.
      sharing.enterBackground();
      now = start.add(const Duration(minutes: 5));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(sharing.saving, isFalse);
      expect(source.watched, [false, true]);
      sharing.enterForeground();
      await pumpEventQueue();
      expect(source.watched, [false, true, false]);
      sharing.dispose();
    });

    test('waiting locations are deleted and consent withdrawn when the connection does not come back within 5 minutes', () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      final queue = TestQueue();
      final server = client((request) =>
          request.url.path.endsWith('/location-consent') ? consent(request) : json({'statusCode': 503}, 503));
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, identity: 'acct', queue: queue,
        clock: () => now, tick: const Duration(milliseconds: 10));
      await sharing.start();
      now = now.add(const Duration(seconds: 10));
      source.fixes.add(fixAt(now));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.paused);

      now = now.add(const Duration(minutes: 4, seconds: 59));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(sharing.phase, SharingPhase.paused);
      now = now.add(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(sharing.phase, SharingPhase.failed);
      expect(sharing.problem, contains('did not come back within 5 minutes'));
      expect(sharing.waiting, 0);
      expect(await queue.read(scope), isEmpty);
      expect(server.bodies.last, {'consented': false});
      sharing.dispose();
    });

    test('locations an interrupted session left are sent first while consent still stands', () async {
      final now = DateTime.utc(2026, 12, 15, 10);
      final queue = TestQueue();
      await queue.write(scope, [
        saved(idA, now.subtract(const Duration(minutes: 3)), 23.80),
        saved(idB, now.subtract(const Duration(minutes: 2)), 23.801),
        saved(idD, now.subtract(const Duration(minutes: 1)), 23.802),
      ]);
      final server = client((request) {
        if (request.method == 'GET') return json({'rideId': r, 'communityId': c, 'consented': true});
        if (request.url.path.endsWith('/location-consent')) return consent(request);
        // The server no longer takes one of them; it is dropped rather than stopping the new session.
        if ((jsonDecode(request.body) as Map)['sampleId'] == idB) return json({'statusCode': 409}, 409);
        return receipt(request);
      });
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: FakeSource(PermissionResult.granted),
        identity: 'acct', queue: queue, clock: () => now);
      await sharing.start();
      await pumpEventQueue();
      expect(server.calls.take(2), ['GET $base/location-consent', 'PUT $base/location-consent']);
      expect([for (final body in server.bodies.skip(2)) (body as Map)['sampleId']], [idA, idB, idD]);
      expect((server.bodies[2] as Map)['capturedAt'], '2026-12-15T09:57:00.000Z');
      expect(sharing.phase, SharingPhase.sharing);
      expect(sharing.trails.last, hasLength(2));
      expect(await queue.read(scope), isEmpty);

      // Another account on this phone does not see them.
      await queue.write(scope, [saved(idA, now, 23.80)]);
      final other = LocationSharing(api: server.api, communityId: c, rideId: r, source: FakeSource(PermissionResult.granted),
        identity: 'someone-else', queue: queue, clock: () => now);
      final before = server.calls.length;
      await other.start();
      expect(server.calls.skip(before), ['PUT $base/location-consent']);
      expect(other.waiting, 0);
      other.dispose();
      sharing.dispose();
    });

    test('locations an interrupted session left are deleted, not sent, once consent was withdrawn', () async {
      final now = DateTime.utc(2026, 12, 15, 10);
      final queue = TestQueue();
      await queue.write(scope, [saved(idA, now.subtract(const Duration(minutes: 3)), 23.80)]);
      final server = client((request) =>
          request.method == 'GET' ? json({'rideId': r, 'communityId': c, 'consented': false}) : consent(request));
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: FakeSource(PermissionResult.granted),
        identity: 'acct', queue: queue, clock: () => now);
      await sharing.start();
      await pumpEventQueue();
      expect(server.calls, ['GET $base/location-consent', 'PUT $base/location-consent']);
      expect(await queue.read(scope), isEmpty);
      expect(sharing.phase, SharingPhase.waitingForFix);
      expect(sharing.waiting, 0);
      sharing.dispose();
    });

    test('a phone that cannot open or save its waiting locations does not share', () async {
      final now = DateTime.utc(2026, 12, 15, 10);
      final queue = TestQueue()..failReads = true;
      final server = client(consent);
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, identity: 'acct', queue: queue,
        clock: () => now);
      await sharing.start();
      expect(sharing.phase, SharingPhase.failed);
      expect(sharing.problem, contains('could not open the locations it saved'));
      expect(server.calls, isEmpty);

      queue
        ..failReads = false
        ..failWrites = true;
      await sharing.start();
      expect(sharing.phase, SharingPhase.waitingForFix);
      source.fixes.add(fixAt(now.add(const Duration(seconds: 10))));
      await pumpEventQueue();
      expect(server.calls.where(isSample), isEmpty);
      expect(sharing.phase, SharingPhase.revokeUncertain);
      expect(sharing.problem, contains('could not save your location'));
      expect(sharing.problem, contains('could not be deleted'));
      expect(server.bodies.last, {'consented': false});

      queue.failWrites = false;
      await sharing.confirmStop();
      expect(sharing.phase, SharingPhase.off);
      sharing.dispose();
    });

    test('saves battery while the rider stands still, and goes back to full accuracy on movement or a periodic check', () async {
      final start = DateTime.utc(2026, 12, 15, 10);
      var now = start;
      final server = client((request) => request.url.path.endsWith('/location-consent') ? consent(request) : receipt(request));
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, clock: () => now,
        tick: const Duration(milliseconds: 10));
      int sent() => server.calls.where(isSample).length;
      Future<void> reading(int seconds, double? speed, {double accuracy = 6}) async {
        now = start.add(Duration(seconds: seconds));
        source.fixes.add(fixAt(now, accuracy: accuracy, speed: speed));
        await pumpEventQueue();
      }

      await sharing.start();
      await reading(10, 0);
      await reading(20, 0.3);
      // An uncertain reading, or one without a speed, does not count towards standing still.
      await reading(30, 0, accuracy: 80);
      await reading(40, 0);
      await reading(50, null);
      await reading(60, 0);
      await reading(70, 0);
      expect(source.watched, [false]);
      expect(sharing.saving, isFalse);
      await reading(80, 0);
      expect(source.watched, [false, true]);
      expect(sharing.saving, isTrue);
      expect(sent(), 8);

      // While saving, a location is sent about once a minute.
      await reading(90, 0);
      await reading(130, 0);
      expect(sent(), 8);
      await reading(135, 0);
      expect(sent(), 9);

      // Riding again switches back at once.
      await reading(140, 4);
      expect(source.watched, [false, true, false]);
      expect(sharing.saving, isFalse);

      // Standing still again saves battery only once a minute has passed since the last change.
      await reading(150, 0);
      await reading(160, 0);
      await reading(170, 0);
      expect(source.watched, [false, true, false]);
      await reading(200, 0);
      expect(source.watched, [false, true, false, true]);

      // After 3 minutes without a reason to change, a full-accuracy watch checks for movement.
      now = start.add(const Duration(seconds: 379));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(source.watched, [false, true, false, true]);
      now = start.add(const Duration(seconds: 380));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(source.watched, [false, true, false, true, false]);
      expect(sharing.saving, isFalse);
      sharing.dispose();
    });

    test('switching profile while a reading is delivered starts a new device watch with the new settings', () async {
      final start = DateTime.utc(2026, 12, 15, 10);
      var now = start;
      final server = client((request) => request.url.path.endsWith('/location-consent') ? consent(request) : receipt(request));
      final source = DeviceLikeSource();
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, clock: () => now);
      await sharing.start();
      for (final seconds in [10, 20, 30]) {
        now = start.add(Duration(seconds: seconds));
        source.device.add(fixAt(now, speed: 0));
        await pumpEventQueue();
      }
      expect(source.created, [false, true]);
      expect(sharing.saving, isTrue);
      expect(source.device.hasListener, isTrue);
      sharing.dispose();
      expect(source.device.hasListener, isFalse);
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

    test('closing the screen deletes waiting locations and withdraws consent', () async {
      final now = DateTime.utc(2026, 12, 15, 10);
      final queue = TestQueue();
      final server = client((request) =>
          request.url.path.endsWith('/location-consent') ? consent(request) : json({'statusCode': 503}, 503));
      final source = FakeSource(PermissionResult.granted);
      final sharing = LocationSharing(api: server.api, communityId: c, rideId: r, source: source, identity: 'acct', queue: queue,
        clock: () => now);
      await sharing.start();
      source.fixes.add(fixAt(now.add(const Duration(seconds: 10))));
      await pumpEventQueue();
      expect(sharing.phase, SharingPhase.paused);
      expect(await queue.read(scope), hasLength(1));
      sharing.dispose();
      await pumpEventQueue();
      expect(await queue.read(scope), isEmpty);
      expect(server.bodies.last, {'consented': false});
    });
  });

  group('battery saving', () {
    test('needs three credible slow readings, and two fast ones or one very fast one to switch back', () {
      final t0 = DateTime.utc(2026, 12, 15, 10);
      var state = AdaptiveLocation.initial;
      // Missing, negative or very uncertain readings start the count again.
      state = state.next(0, 5, t0).next(0, 5, t0).next(null, 5, t0);
      state = state.next(0, 5, t0).next(0, 5, t0).next(-1, 5, t0);
      state = state.next(0, 5, t0).next(0, 5, t0).next(0, 250, t0);
      // Slow but too uncertain to be sure.
      state = state.next(0, 5, t0).next(0, 5, t0).next(0.2, 60, t0);
      expect(state.saving, isFalse);
      state = state.next(0, 5, t0).next(0.5, 50, t0).next(0, 5, t0);
      expect(state.saving, isTrue);
      expect(state.next(2.5, 5, t0).saving, isTrue);
      expect(state.next(2.5, 5, t0).next(2.1, 5, t0).saving, isFalse);
      expect(state.next(3, 5, t0).saving, isFalse);

      expect(state.shouldProbe(t0.add(const Duration(minutes: 2, seconds: 59))), isFalse);
      expect(state.shouldProbe(t0.add(const Duration(minutes: 3))), isTrue);
      final probing = AdaptiveLocation.probing(t0.add(const Duration(minutes: 3)));
      expect(probing.saving, isFalse);
      final soon = t0.add(const Duration(minutes: 3, seconds: 59));
      expect(probing.next(0, 5, soon).next(0, 5, soon).next(0, 5, soon).saving, isFalse);
      final later = t0.add(const Duration(minutes: 4));
      expect(probing.next(0, 5, later).next(0, 5, later).next(0, 5, later).saving, isTrue);
    });
  });

  group('saved locations', () {
    test('are kept encrypted per account and ride, and old or unreadable rows are removed', () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      const key = 'groupify.location.v1.$scope';
      final now = DateTime.utc(2026, 12, 15, 10);
      final queue = SecureLocationQueue(clock: () => now);
      expect(queue.persistent, isTrue);
      expect(await queue.read(scope), isEmpty);

      final old = saved(idA, now.subtract(const Duration(days: 30, seconds: 1)), 23.80);
      final fresh = saved(idB, now.subtract(const Duration(days: 29)), 23.81);
      await queue.write(scope, [old, fresh]);
      expect((await storage.readAll()).keys, [key]);
      final read = await queue.read(scope);
      expect(read.map((point) => point.sampleId), [idB]);
      expect(read.single.capturedAt, fresh.capturedAt);
      expect(read.single.latitude, 23.81);
      expect(jsonDecode((await storage.read(key: key))!), hasLength(1));

      await queue.write(scope, const []);
      expect(await storage.readAll(), isEmpty);

      for (final unreadable in ['not json', '{}', '[{"sampleId":"$idA"}]',
          '[{"sampleId":"$idA","capturedAt":"2026-12-15T10:00:00.000","latitude":1,"longitude":2,"accuracyM":3}]']) {
        await storage.write(key: key, value: unreadable);
        expect(await queue.read(scope), isEmpty, reason: unreadable);
        expect(await storage.readAll(), isEmpty, reason: unreadable);
      }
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

    test('saves each message before sending it, keeps an unclear one with its key, and sends the rest in order', () async {
      final queue = TestChatQueue();
      var offline = true;
      final savedWhenSent = <bool>[];
      var sequence = 0;
      final server = client((request) async {
        if (request.method == 'GET') return json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []});
        final body = jsonDecode(request.body) as Map;
        savedWhenSent.add((await queue.read(chatScope)).any((draft) => draft.requestKey == body['requestKey']));
        if (offline) throw http.ClientException('connection reset');
        sequence++;
        return json({'message': {...chat('b111111$sequence-1111-4111-8111-111111111111', sequence, 'sender'), 'body': body['text']}});
      });
      final room = RideChat(api: server.api, communityId: c, rideId: r, identity: 'acct', queue: queue);
      room.openChat();
      await pumpEventQueue();
      expect(room.draftsReady, isTrue);

      await room.send('On my way');
      expect(room.drafts.single.problem, startsWith('Not confirmed.'));
      expect(room.drafts.single.unclear, isTrue);
      final first = (server.bodies.last as Map)['requestKey'];
      expect((await queue.read(chatScope)).single.requestKey, first);

      // A second message waits behind the unclear one, so the group sees them in the order written.
      await room.send('Regroup at the fuel stop', announcement: true);
      expect(server.calls.where((call) => call.startsWith('POST')), hasLength(1));
      expect(room.drafts.map((d) => d.text), ['On my way', 'Regroup at the fuel stop']);
      expect(await queue.read(chatScope), hasLength(2));

      offline = false;
      await room.retry();
      await pumpEventQueue();
      final posts = [for (var i = 0; i < server.calls.length; i++) if (server.calls[i].startsWith('POST')) server.bodies[i] as Map];
      expect(posts.map((body) => body['requestKey']), [first, first, isNot(first)]);
      expect(posts.last['text'], 'Regroup at the fuel stop');
      expect(server.calls.last, 'POST $base/messages/announcements');
      expect(savedWhenSent, everyElement(isTrue));
      expect(room.drafts, isEmpty);
      expect(await queue.read(chatScope), isEmpty);
      expect(room.messages.map((m) => m.body), ['On my way', 'Regroup at the fuel stop']);
      room.dispose();
    });

    test('a message goes out only after the phone confirms it is saved', () async {
      final queue = HeldChatQueue();
      final answer = Completer<void>();
      var sequence = 0;
      final server = client((request) async {
        if (request.method == 'GET') return json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []});
        final body = jsonDecode(request.body) as Map;
        if (body['text'] == 'On my way') await answer.future;
        sequence++;
        return json({'message': {...chat(body['requestKey'] as String, sequence, 'sender'), 'body': body['text']}});
      });
      List<Object?> sent() => [for (var i = 0; i < server.calls.length; i++) if (server.calls[i].startsWith('POST')) (server.bodies[i] as Map)['text']];
      final room = RideChat(api: server.api, communityId: c, rideId: r, identity: 'acct', queue: queue);
      room.openChat();
      await pumpEventQueue();

      // The first message is on its way, and the second is still being saved when the first is confirmed.
      final first = room.send('On my way');
      await pumpEventQueue();
      queue.hold = true;
      final second = room.send('Fuel stop in 5 minutes');
      await pumpEventQueue();
      answer.complete();
      await pumpEventQueue();
      await room.refresh();
      await pumpEventQueue();
      expect(sent(), ['On my way']);

      // The phone could not save it: the rider gets the text back, it is never sent, and the phone does not keep it.
      queue.hold = false;
      queue.held.single.complete(false);
      await first;
      await second;
      await pumpEventQueue();
      expect(room.returned?.text, 'Fuel stop in 5 minutes');
      expect(room.drafts, isEmpty);
      expect(await queue.read(chatScope), isEmpty);
      await room.refresh();
      expect(sent(), ['On my way']);

      // Once the save is confirmed, it goes out.
      queue.hold = true;
      final third = room.send('Regroup at Savar');
      await pumpEventQueue();
      await room.refresh();
      expect(sent(), ['On my way']);
      queue.hold = false;
      queue.held.last.complete(true);
      await third;
      expect(sent(), ['On my way', 'Regroup at Savar']);
      expect(room.drafts, isEmpty);
      room.close();
      room.dispose();
    });

    test('unsent messages saved before a restart are sent once chat has loaded', () async {
      final queue = TestChatQueue();
      await queue.write(chatScope, [
        ChatDraft(requestKey: idA, text: 'Left the city', announcement: false, createdAt: DateTime.utc(2026, 12, 15, 9, 50)),
        ChatDraft(requestKey: idB, text: 'Tea break at Savar', announcement: false, createdAt: DateTime.utc(2026, 12, 15, 9, 51)),
      ]);
      var readFails = true;
      var sequence = 0;
      final server = client((request) {
        if (request.method == 'GET') {
          return readFails ? json({'statusCode': 503}, 503) : json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []});
        }
        final body = jsonDecode(request.body) as Map;
        sequence++;
        return json({'message': {...chat(body['requestKey'] as String, sequence, 'sender'), 'body': body['text']}});
      });
      final room = RideChat(api: server.api, communityId: c, rideId: r, identity: 'acct', queue: queue,
        interval: const Duration(milliseconds: 10));
      // The live screen reads them early to count them; nothing is sent before chat opens.
      await room.loadDrafts();
      expect(room.drafts.map((d) => d.text), ['Left the city', 'Tea break at Savar']);
      expect(server.calls, isEmpty);

      // Not before a fresh read of the conversation succeeds.
      room.openChat();
      await pumpEventQueue();
      expect(room.error, isNotNull);
      expect(server.calls.where((call) => call.startsWith('POST')), isEmpty);
      readFails = false;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final keys = [for (var i = 0; i < server.calls.length; i++) if (server.calls[i].startsWith('POST')) (server.bodies[i] as Map)['requestKey']];
      expect(keys, [idA, idB]);
      expect(room.drafts, isEmpty);
      expect(await queue.read(chatScope), isEmpty);
      room.close();
      room.dispose();
    });

    test('an unclear message is tried again after 15, 30, 60 and then every 120 seconds while chat is open', () async {
      var now = DateTime.utc(2026, 12, 15, 10);
      final server = client((request) => request.method == 'GET'
          ? json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []})
          : json({'statusCode': 503}, 503));
      final room = RideChat(api: server.api, communityId: c, rideId: r, interval: const Duration(milliseconds: 5), clock: () => now);
      int tries() => server.calls.where((call) => call.startsWith('POST')).length;
      Future<void> after(int seconds) async {
        now = now.add(Duration(seconds: seconds));
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }

      room.openChat();
      await pumpEventQueue();
      await room.send('On my way');
      expect(tries(), 1);
      await after(14);
      expect(tries(), 1);
      await after(1);
      expect(tries(), 2);
      await after(29);
      expect(tries(), 2);
      await after(1);
      expect(tries(), 3);
      await after(60);
      expect(tries(), 4);
      await after(119);
      expect(tries(), 4);
      await after(1);
      expect(tries(), 5);
      await after(120);
      expect(tries(), 6);

      // Closed chat does not retry; opening it again tries at once.
      room.close();
      await after(600);
      expect(tries(), 6);
      room.openChat();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(tries(), 7);
      room.close();
      room.dispose();
    });

    test('a refused message is held for the rider, and the ones after it wait', () async {
      var refuse = true;
      final server = client((request) {
        if (request.method == 'GET') return json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []});
        if (refuse) return json({'statusCode': 403}, 403);
        final body = jsonDecode(request.body) as Map;
        return json({'message': {...chat(body['requestKey'] as String, 7, 'sender'), 'body': body['text']}});
      });
      final room = RideChat(api: server.api, communityId: c, rideId: r, interval: const Duration(milliseconds: 5));
      int tries() => server.calls.where((call) => call.startsWith('POST')).length;
      room.openChat();
      await pumpEventQueue();
      await room.send('Regroup at the fuel stop', announcement: true);
      expect(room.drafts.single.held, isTrue);
      expect(room.drafts.single.problem, contains('Only the ride Leader'));
      await room.send('See you there');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(tries(), 1);
      expect(room.drafts, hasLength(2));

      // Discarding the refused one lets the next go.
      refuse = false;
      await room.discard(room.drafts.first);
      await pumpEventQueue();
      expect(tries(), 2);
      // Chat checks for new messages every 5 ms here, so a check can come after the send: read the send's own body.
      expect((server.bodies[server.calls.lastIndexWhere((call) => call.startsWith('POST'))] as Map)['text'], 'See you there');
      expect(room.drafts, isEmpty);
      room.close();
      room.dispose();
    });

    test('a phone that cannot read or save messages does not send them', () async {
      final queue = TestChatQueue()..failReads = true;
      final server = client((request) => request.method == 'GET'
          ? json({'rideId': r, 'communityId': c, 'nextCursor': null, 'messages': []})
          : json({'statusCode': 500}, 500));
      final room = RideChat(api: server.api, communityId: c, rideId: r, identity: 'acct', queue: queue);
      room.openChat();
      await pumpEventQueue();
      expect(room.draftsReady, isFalse);
      expect(room.storageProblem, contains('sending is paused'));
      await room.send('On my way');
      expect(room.drafts, isEmpty);

      queue
        ..failReads = false
        ..failWrites = true;
      await room.retryStorage();
      expect(room.draftsReady, isTrue);
      expect(room.storageProblem, isNull);
      await room.send('On my way');
      expect(room.drafts, isEmpty);
      expect(room.returned?.text, 'On my way');
      expect(room.returned?.problem, contains('could not save the message'));
      expect(server.calls.where((call) => call.startsWith('POST')), isEmpty);
      room.close();
      room.dispose();
    });

    test('at most 100 messages wait, and closing chat for good deletes the unsent ones', () async {
      final queue = TestChatQueue();
      await queue.write(chatScope, [
        for (var i = 0; i < ChatQueue.maxDrafts; i++)
          ChatDraft(requestKey: newRequestKey(), text: 'Message $i', announcement: false, createdAt: DateTime.utc(2026, 12, 15, 9, i % 60)),
      ]);
      final server = client((request) => json({'statusCode': 503}, 503));
      final room = RideChat(api: server.api, communityId: c, rideId: r, identity: 'acct', queue: queue);
      room.openChat();
      await pumpEventQueue();
      expect(room.drafts, hasLength(100));
      await room.send('One more');
      expect(room.returned?.problem, startsWith('100 messages are waiting'));
      expect(room.drafts, hasLength(100));

      room.shutDown('This ride has ended.');
      await pumpEventQueue();
      expect(room.deletedOnEnd, 100);
      expect(room.drafts, isEmpty);
      expect(await queue.read(chatScope), isEmpty);
      room.dispose();
    });

    test('unsent messages are kept encrypted per account and ride, and unreadable rows are removed', () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      const key = 'groupify.chat.v1.$chatScope';
      final queue = SecureChatQueue();
      expect(queue.persistent, isTrue);
      final draft = ChatDraft(requestKey: idA, text: 'Line one\nLine two 🏍️', announcement: true,
        createdAt: DateTime.utc(2026, 12, 15, 9, 50, 1, 123));
      await queue.write(chatScope, [draft]);
      expect((await storage.readAll()).keys, [key]);
      final read = (await queue.read(chatScope)).single;
      expect([read.requestKey, read.text, read.announcement, read.createdAt], [idA, 'Line one\nLine two 🏍️', true, draft.createdAt]);
      await queue.write(chatScope, const []);
      expect(await storage.readAll(), isEmpty);

      for (final unreadable in ['not json', '[1]',
          '[{"requestKey":"$idA","kind":"shout","text":"Hi","createdAt":"2026-12-15T09:50:00.000Z"}]',
          '[{"requestKey":"$idA","kind":"text","text":"bell\\u0007","createdAt":"2026-12-15T09:50:00.000Z"}]',
          '[{"requestKey":"$idA","kind":"text","text":"Hi","createdAt":"2026-12-15T09:50:00.000"}]',
          '[{"requestKey":"$idA","kind":"text","text":"Hi","createdAt":"2026-12-15T09:50:00.000Z","extra":1}]']) {
        await storage.write(key: key, value: unreadable);
        expect(await queue.read(chatScope), isEmpty, reason: unreadable);
        expect(await storage.readAll(), isEmpty, reason: unreadable);
      }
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
      final named = RoutePlan(revision: 1, destination: const RidePoint(24.0, 90.4, name: 'Lakeview Point'),
        breakpoints: const [RidePoint(23.85, 90.4, name: 'Riverside Cafe'), RidePoint(23.9, 90.4)]);
      expect([for (var i = 0; i < 3; i++) stopName(named, i)], ['Riverside Cafe', 'Breakpoint\u00A02', 'Lakeview Point']);
      final now = DateTime(2026, 12, 15, 10);
      expect(agoShort(now.subtract(const Duration(seconds: 3)), now), 'just now');
      expect(agoShort(now.subtract(const Duration(seconds: 42)), now), '42\u00A0s ago');
      expect(agoShort(now.subtract(const Duration(minutes: 6)), now), '6\u00A0min ago');
      expect(accuracy(12.4), '±12\u00A0m');
      expect(riderLabel(rider), 'Rider ·abcd');
    });
  });
}
