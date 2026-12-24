import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/live/ptt.dart';
import 'package:groupify/live/ride_chat.dart';
import 'package:groupify/live/ride_signals.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const other = '33333333-3333-4333-8333-333333333333';

class FakeSocket implements SignalSocket {
  final incoming = StreamController<dynamic>();
  final sent = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  Stream<dynamic> get messages => incoming.stream;

  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, dynamic>);

  @override
  Future<void> close() async {
    closed = true;
    await incoming.close();
  }

  void frame(String event, Map<String, dynamic> data) =>
      incoming.add(jsonEncode({'event': event, 'requestId': 'x', 'data': data}));
}

/// Hands out fake sockets and records what was asked for.
class Connector {
  final sockets = <FakeSocket>[];
  final urls = <Uri>[];
  final tokens = <String>[];
  bool refuse = false;

  Future<SignalSocket> call(Uri url, String token) async {
    urls.add(url);
    tokens.add(token);
    if (refuse) throw StateError('down');
    final socket = FakeSocket();
    sockets.add(socket);
    return socket;
  }
}

/// A feed a test drives by hand.
class FakeFeed implements RideSignalFeed {
  final controllers = <StreamController<Set<RideTopic>>>[];
  bool live = false;

  @override
  Stream<Set<RideTopic>> topics(String communityId, String rideId) {
    final controller = StreamController<Set<RideTopic>>.broadcast();
    controllers.add(controller);
    return controller.stream;
  }

  @override
  bool isLive(String rideId) => live;

  void hint(Set<RideTopic> topics) {
    for (final controller in controllers) {
      controller.add(topics);
    }
  }
}

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  test('the events address follows the API origin', () {
    expect(RideSignals.eventsUrl('https://api.example.com').toString(), 'wss://api.example.com/v1/events');
    expect(RideSignals.eventsUrl('http://127.0.0.1:3000').toString(), 'ws://127.0.0.1:3000/v1/events');
    expect(RideSignals.eventsUrl(''), isNull);
  });

  test('following a ride connects once, subscribes, and turns frames into hints', () async {
    final connector = Connector();
    final signals = RideSignals(tokenProvider: () => 'token', connector: connector.call, baseUrl: 'https://api.test');
    final seen = <Set<RideTopic>>[];
    final first = signals.topics(c, r.toUpperCase()).listen(seen.add);
    final second = signals.topics(c, r).listen((_) {});
    await pumpEventQueue();
    expect(connector.sockets, hasLength(1));
    expect(connector.tokens, ['token']);
    final socket = connector.sockets.single;
    expect(socket.sent, [{'event': 'subscribe', 'communityId': c, 'rideId': r}]);
    expect(signals.isLive(r), isFalse);

    socket.frame('connected', {'status': 'ok'});
    socket.frame('subscribed', {'rideId': r});
    await pumpEventQueue();
    expect(signals.isLive(r), isTrue);
    // A new subscription fetches everything once, since changes may have been missed.
    expect(seen.single, RideTopic.values.toSet());

    socket.frame('ride_changed', {'rideId': r, 'topics': ['chat', 'unknown']});
    socket.frame('ride_changed', {'rideId': other, 'topics': ['chat']});
    socket.incoming.add('not json');
    await pumpEventQueue();
    expect(seen.last, {RideTopic.chat});
    expect(seen, hasLength(2));

    await first.cancel();
    expect(socket.sent, hasLength(1));
    await second.cancel();
    expect(socket.sent.last, {'event': 'unsubscribe', 'rideId': r});
    expect(socket.closed, isTrue);
  });

  test('a refused subscription stops counting as live', () async {
    final connector = Connector();
    final signals = RideSignals(tokenProvider: () => 'token', connector: connector.call, baseUrl: 'https://api.test');
    final subscription = signals.topics(c, r).listen((_) {});
    await pumpEventQueue();
    connector.sockets.single.frame('subscribed', {'rideId': r});
    await pumpEventQueue();
    connector.sockets.single.frame('unsubscribed', {'rideId': r, 'status': 403});
    await pumpEventQueue();
    expect(signals.isLive(r), isFalse);
    await subscription.cancel();
  });

  test('a dropped connection reconnects with a growing delay and subscribes again', () {
    fakeAsync((async) {
      final connector = Connector()..refuse = true;
      final signals = RideSignals(tokenProvider: () => 'token', connector: connector.call, baseUrl: 'https://api.test');
      final subscription = signals.topics(c, r).listen((_) {});
      async.flushMicrotasks();
      expect(connector.urls, hasLength(1));
      async.elapse(const Duration(seconds: 2));
      expect(connector.urls, hasLength(2));
      async.elapse(const Duration(seconds: 3));
      expect(connector.urls, hasLength(2));
      connector.refuse = false;
      async.elapse(const Duration(seconds: 2));
      expect(connector.sockets, hasLength(1));
      connector.sockets.single.frame('connected', {'status': 'ok'});
      connector.sockets.single.frame('subscribed', {'rideId': r});
      async.flushMicrotasks();
      expect(signals.isLive(r), isTrue);

      unawaited(connector.sockets.single.incoming.close());
      async.flushMicrotasks();
      expect(signals.isLive(r), isFalse);
      async.elapse(const Duration(seconds: 2));
      expect(connector.sockets, hasLength(2));
      expect(connector.sockets.last.sent.single['event'], 'subscribe');

      signals.close();
      unawaited(subscription.cancel());
      async.flushMicrotasks();
      expect(connector.sockets.last.closed, isTrue);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('without a session or an origin nothing connects', () async {
    final connector = Connector();
    final none = RideSignals(tokenProvider: () => null, connector: connector.call, baseUrl: 'https://api.test');
    final empty = RideSignals(tokenProvider: () => 'token', connector: connector.call, baseUrl: '');
    final a = none.topics(c, r).listen((_) {});
    final b = empty.topics(c, r).listen((_) {});
    await pumpEventQueue();
    expect(connector.urls, isEmpty);
    expect(empty.available, isFalse);
    await a.cancel();
    await b.cancel();
  });

  test('a chat hint refreshes at once and live hints slow the poll', () {
    fakeAsync((async) {
      var reads = 0;
      final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
        reads++;
        return json({'rideId': r, 'communityId': c, 'messages': <Object>[], 'nextCursor': null});
      }));
      final feed = FakeFeed()..live = true;
      final chat = RideChat(api: api, communityId: c, rideId: r, signals: feed)..openChat();
      async.flushMicrotasks();
      final opened = reads;
      expect(opened, greaterThanOrEqualTo(1));
      feed.hint({RideTopic.locations});
      async.flushMicrotasks();
      expect(reads, opened);
      feed.hint({RideTopic.chat});
      async.flushMicrotasks();
      expect(reads, opened + 1);
      // The 10 second poll waits a minute while hints arrive.
      async.elapse(const Duration(seconds: 30));
      expect(reads, opened + 1);
      async.elapse(const Duration(seconds: 31));
      expect(reads, opened + 2);
      chat.dispose();
    });
  });

  test('a speaker hint checks the floor at once and live hints space the checks', () {
    fakeAsync((async) {
      var reads = 0;
      final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
        if (request.method == 'GET') reads++;
        return json({'rideId': r, 'speaker': null});
      }));
      final feed = FakeFeed()..live = true;
      final ptt = PttController(api: api, communityId: c, rideId: r, role: CommunityRole.member, signals: feed,
        clock: () => DateTime.fromMillisecondsSinceEpoch(0).add(async.elapsed))..start();
      async.flushMicrotasks();
      expect(reads, 1);
      async.elapse(const Duration(seconds: 4));
      expect(reads, 1);
      feed.hint({RideTopic.speaker});
      async.flushMicrotasks();
      expect(reads, 2);
      async.elapse(const Duration(seconds: 11));
      expect(reads, 3);
      ptt.dispose();
      async.flushMicrotasks();
    });
  });
}
