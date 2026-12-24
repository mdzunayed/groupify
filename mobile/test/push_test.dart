import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/live/push.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';

class FakeMessaging implements PushMessaging {
  bool allow = true;
  String? current = 'token-1';
  int forgotten = 0;
  Map<String, dynamic>? initial;
  final refresh = StreamController<String>.broadcast();
  final taps = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Future<bool> requestPermission() async => allow;
  @override
  Future<String?> token() async => current;
  @override
  Stream<String> get tokenRefresh => refresh.stream;
  @override
  Stream<Map<String, dynamic>> get opened => taps.stream;
  @override
  Future<Map<String, dynamic>?> initialOpen() async => initial;
  @override
  Future<void> forget() async => forgotten++;
  @override
  String get platform => 'android';
}

/// Records the push-device requests and the bearer each one carried.
class Server {
  final calls = <(String method, String? bearer, Object? body)>[];
  int? fail;

  ApiClient api(String? Function() session) => ApiClient(baseUrl: 'https://api.test', tokenProvider: session,
    client: MockClient((request) async {
      calls.add((request.method, request.headers['Authorization'], request.body.isEmpty ? null : jsonDecode(request.body)));
      return http.Response('', fail ?? 204);
    }));
}

List<Object?> fields((String, String?, Object?) call) => [call.$1, call.$2, call.$3];

void main() {
  test('only Groupify notifications with ride ids open a ride', () {
    final open = PushOpen.fromData({'type': 'sos', 'communityId': c.toUpperCase(), 'rideId': r});
    expect(open?.kind, PushKind.sos);
    expect(open?.communityId, c);
    expect(PushOpen.fromData({'type': 'ride_started', 'communityId': c, 'rideId': r})?.kind, PushKind.rideStarted);
    expect(PushOpen.fromData({'type': 'chat', 'communityId': c, 'rideId': r})?.kind, PushKind.chat);
    expect(PushOpen.fromData({'type': 'other', 'communityId': c, 'rideId': r}), isNull);
    expect(PushOpen.fromData({'type': 'sos', 'communityId': 'x', 'rideId': r}), isNull);
    expect(PushOpen.fromData({'type': 'sos', 'rideId': r}), isNull);
  });

  test('after permission the token is registered, and registered again when Firebase changes it', () async {
    final server = Server();
    final messaging = FakeMessaging();
    final push = PushRegistration(api: server.api(() => 'session-a'), messaging: messaging);
    await push.start();
    await push.start();
    expect(server.calls.map(fields), [['PUT', 'Bearer session-a', {'token': 'token-1', 'platform': 'android'}]]);
    expect(push.registered, 'token-1');
    messaging.refresh.add('token-2');
    await pumpEventQueue();
    expect(server.calls.last.$3, {'token': 'token-2', 'platform': 'android'});
    expect(push.registered, 'token-2');
  });

  test('a refusal or a failure registers nothing and never throws', () async {
    final server = Server();
    final refused = PushRegistration(api: server.api(() => 's'), messaging: FakeMessaging()..allow = false);
    await refused.start();
    expect(server.calls, isEmpty);
    expect(refused.registered, isNull);
    server.fail = 503;
    final failing = PushRegistration(api: server.api(() => 's'), messaging: FakeMessaging());
    await failing.start();
    expect(failing.registered, isNull);
  });

  test('sign out unregisters with the ending session and deletes the phone token', () async {
    final server = Server();
    final messaging = FakeMessaging();
    final push = PushRegistration(api: server.api(() => null), messaging: messaging);
    final signedIn = PushRegistration(api: server.api(() => 'session-a'), messaging: messaging);
    await signedIn.start();
    final token = signedIn.detach();
    expect(token, 'token-1');
    expect(signedIn.registered, isNull);
    await push.release(token!, session: 'session-a');
    expect(fields(server.calls.last), ['DELETE', 'Bearer session-a', {'token': 'token-1'}]);
    expect(messaging.forgotten, 1);
    // A session that ended elsewhere cannot tell the server; the phone token is still deleted.
    await push.release('token-1');
    expect(server.calls, hasLength(2));
    expect(messaging.forgotten, 2);
    // Detached registration follows no more token changes.
    messaging.refresh.add('token-3');
    await pumpEventQueue();
    expect(server.calls, hasLength(2));
  });

  test('a tap before anything listens waits for the shell; later taps are delivered', () async {
    final messaging = FakeMessaging()..initial = {'type': 'sos', 'communityId': c, 'rideId': r};
    final push = PushRegistration(api: Server().api(() => 's'), messaging: messaging);
    await push.start();
    final pending = push.takePending();
    expect(pending?.kind, PushKind.sos);
    expect(push.takePending(), isNull);
    final seen = <PushOpen>[];
    final listening = push.opened.listen(seen.add);
    messaging.taps.add({'type': 'chat', 'communityId': c, 'rideId': r});
    messaging.taps.add({'type': 'unknown'});
    await pumpEventQueue();
    expect(seen.single.kind, PushKind.chat);
    await listening.cancel();
  });
}
