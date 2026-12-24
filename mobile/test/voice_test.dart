import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/voice.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const session = '66666666-6666-4666-8666-666666666666';
final start = DateTime.utc(2026, 12, 24, 10);

/// The server's voice token endpoint: publishing rights only while [holder] is true.
class VoiceServer {
  bool holder = false;
  int? status;
  final calls = <Object?>[];
  DateTime now = start;

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    expect(request.url.path, '/v1/communities/$c/rides/$r/voice/token');
    calls.add(jsonDecode(request.body));
    if (status != null) return http.Response(jsonEncode({'statusCode': status}), status!, headers: {'content-type': 'application/json'});
    return http.Response(jsonEncode({
      'appId': '0123456789abcdef0123456789abcdef', 'channel': 'ride-$r', 'uid': 42, 'token': 'token-${calls.length}',
      'canPublish': holder, 'expiresAt': now.add(const Duration(minutes: 10)).toIso8601String(),
      'publishUntil': holder ? now.add(const Duration(seconds: 30)).toIso8601String() : null,
    }), 200, headers: {'content-type': 'application/json'});
  }));
}

class FakeTransport implements VoiceTransport {
  final controller = StreamController<VoiceEvent>.broadcast();
  final log = <String>[];
  bool microphone = true;
  int microphoneAsks = 0;

  @override
  Stream<VoiceEvent> get events => controller.stream;

  @override
  Future<bool> requestMicrophone() async {
    microphoneAsks++;
    return microphone;
  }

  @override
  Future<void> join(VoiceToken token) async => log.add('join ${token.canPublish ? 'publish' : 'listen'}');

  @override
  Future<void> renew(VoiceToken token) async => log.add('renew ${token.canPublish ? 'publish' : 'listen'}');

  @override
  Future<void> setTalking(bool talking) async => log.add(talking ? 'talk' : 'mute');

  @override
  Future<void> leave() async => log.add('leave');
}

void main() {
  late VoiceServer server;
  late FakeTransport transport;

  PttVoice voiceFor(FakeAsync async) => PttVoice(api: server.api(), transport: transport, communityId: c, rideId: r,
    sessionId: session, clock: () => start.add(async.elapsed));

  setUp(() {
    server = VoiceServer();
    transport = FakeTransport();
  });

  test('joins the ride channel to listen when started, for its own control session', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      expect(transport.log, ['join listen']);
      expect(server.calls.single, {'sessionId': session});
      expect(voice.status, VoiceStatus.connecting);
      transport.controller.add(const VoiceConnected());
      async.flushMicrotasks();
      expect(voice.status, VoiceStatus.listening);
      expect(voice.available, isTrue);
      voice.dispose();
      async.flushMicrotasks();
      expect(transport.log.last, 'leave');
    });
  });

  test('a server without a voice service leaves the screen floor control only', () {
    fakeAsync((async) {
      server.status = 503;
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      expect(voice.status, VoiceStatus.unavailable);
      expect(voice.available, isFalse);
      expect(transport.log, isEmpty);
      var allowed = false;
      voice.ensureMicrophone().then((value) => allowed = value);
      async.flushMicrotasks();
      expect(allowed, isTrue, reason: 'floor control needs no microphone');
      expect(transport.microphoneAsks, 0);
      voice.sync(holdsFloor: true);
      async.elapse(const Duration(minutes: 5));
      expect(transport.log, isEmpty);
      expect(server.calls, hasLength(1), reason: 'it does not keep asking');
      voice.dispose();
    });
  });

  test('other failures are retried', () {
    fakeAsync((async) {
      server.status = 500;
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      expect(voice.status, VoiceStatus.trouble);
      server.status = null;
      async.elapse(const Duration(seconds: 15));
      expect(transport.log, ['join listen']);
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('sends the microphone only with a publishing token, renews it every 20 seconds and stops when the floor is gone', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      transport.controller.add(const VoiceConnected());
      async.flushMicrotasks();

      server.holder = true;
      voice.sync(holdsFloor: true);
      async.flushMicrotasks();
      expect(transport.log, ['join listen', 'renew publish', 'talk']);
      expect(voice.status, VoiceStatus.talking);

      async.elapse(const Duration(seconds: 20));
      expect(transport.log.last, 'renew publish');
      expect(server.calls, hasLength(3));

      // Interrupted: the server stops granting the right to publish, so the phone stops sending at the next renewal.
      server.holder = false;
      async.elapse(const Duration(seconds: 20));
      expect(transport.log.sublist(transport.log.length - 2), ['renew listen', 'mute']);
      expect(voice.status, VoiceStatus.listening);
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('stops sending at once when the screen gives the floor back', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      server.holder = true;
      voice.sync(holdsFloor: true);
      async.flushMicrotasks();
      expect(voice.status, VoiceStatus.talking);
      voice.sync(holdsFloor: false);
      async.flushMicrotasks();
      expect(transport.log.last, 'mute');
      expect(voice.localLevel, 0);
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('a token without publishing rights does not open the microphone', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      voice.sync(holdsFloor: true);
      async.flushMicrotasks();
      expect(transport.log, ['join listen', 'renew listen']);
      expect(transport.log, isNot(contains('talk')));
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('asks for the microphone once and explains a refusal', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      transport.microphone = false;
      bool? allowed;
      voice.ensureMicrophone().then((value) => allowed = value);
      async.flushMicrotasks();
      expect(allowed, isFalse);
      expect(voice.problem, contains('microphone'));

      transport.microphone = true;
      voice.ensureMicrophone().then((value) => allowed = value);
      async.flushMicrotasks();
      expect(allowed, isTrue);
      voice.ensureMicrophone().then((value) => allowed = value);
      async.flushMicrotasks();
      expect(transport.microphoneAsks, 2, reason: 'a granted microphone is not asked for again');
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('levels come from the engine, and a report about one side keeps the other', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      transport.controller.add(const VoiceLevel(remote: 120, local: -1));
      async.flushMicrotasks();
      expect(voice.remoteLevel, 120);
      transport.controller.add(const VoiceLevel(remote: -1, local: 200));
      async.flushMicrotasks();
      expect(voice.remoteLevel, 120);
      expect(voice.localLevel, 0, reason: 'the microphone is not on');
      transport.controller.add(const VoiceDisconnected());
      async.flushMicrotasks();
      expect(voice.status, VoiceStatus.trouble);
      expect(voice.remoteLevel, 0);
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('a channel the engine gave up on is left and joined again, still talking if the floor is kept', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      server.holder = true;
      voice.sync(holdsFloor: true);
      async.flushMicrotasks();
      transport.log.clear();
      transport.controller.add(const VoiceFailed());
      async.flushMicrotasks();
      expect(voice.status, VoiceStatus.trouble);
      expect(transport.log, ['leave']);
      async.elapse(const Duration(seconds: 15));
      expect(transport.log, ['leave', 'join publish', 'renew publish', 'talk']);
      expect(voice.status, VoiceStatus.talking);
      voice.dispose();
      async.flushMicrotasks();
    });
  });

  test('leaves the channel when stopped and rejoins when started again', () {
    fakeAsync((async) {
      final voice = voiceFor(async);
      voice.start();
      async.flushMicrotasks();
      voice.stop();
      async.flushMicrotasks();
      expect(transport.log, ['join listen', 'leave']);
      async.elapse(const Duration(minutes: 20));
      expect(server.calls, hasLength(1), reason: 'no renewals once stopped');
      voice.start();
      async.flushMicrotasks();
      expect(transport.log.last, 'join listen');
      voice.dispose();
      async.flushMicrotasks();
    });
  });
}
