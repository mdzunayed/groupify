import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/ptt.dart';
import 'package:groupify/live/voice.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/ptt_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const me = '33333333-3333-4333-8333-333333333333';
const leader = '44444444-4444-4444-8444-44444444abcd';
const member = '55555555-5555-4555-8555-55555555beef';
const session = '66666666-6666-4666-8666-666666666666';
const earlier = '77777777-7777-4777-8777-777777777777';
const base = '/v1/communities/$c/rides/$r/speaker';
const claimedAt = '2026-12-15T13:05:00.000Z';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// The server's single speaker slot, with the backend's rules: an empty floor or the same session takes it, a Leader or
/// Co-leader replaces a Member, anything else is busy; release needs the account, session and fence.
class Floor {
  Floor({this.myRole = 'Member'});
  String myRole;
  String? account, role, sessionId;
  int fence = 0;
  final calls = <String>[];
  final bodies = <Object?>[];

  /// Makes every request fail as if there were no connection, or answer with this status.
  bool offline = false;
  int? status;

  /// Claims that reach the server but whose answer is lost.
  bool loseClaimAnswer = false;

  /// Whether the server has a voice service (ADR-084).
  bool voice = true;

  void hold(String who, String asRole, {String? withSession}) {
    account = who; role = asRole; sessionId = withSession ?? '99999999-9999-4999-8999-999999999999'; fence++;
  }

  void free() { account = role = sessionId = null; fence++; }

  Map<String, Object?> get state => {'rideId': r, 'speaker': account == null ? null : {
    'accountId': account, 'role': role, 'claimedAt': claimedAt,
    'control': account == me ? {'sessionId': sessionId, 'fence': '$fence'} : null,
  }};

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    calls.add('${request.method} ${request.url.path}');
    bodies.add(request.body.isEmpty ? null : jsonDecode(request.body));
    if (offline) throw http.ClientException('offline');
    if (status != null) return json({'statusCode': status}, status!);
    switch ((request.method, request.url.path)) {
      case ('GET', base):
        return json(state);
      case ('POST', '$base/claim'):
        final asked = (jsonDecode(request.body) as Map)['sessionId'] as String;
        final same = account == me && sessionId == asked;
        final mayReplace = account != null && account != me && role == 'Member' && myRole != 'Member';
        if (account != null && !same && !mayReplace) return json({'statusCode': 409}, 409);
        if (!same) { account = me; role = myRole; sessionId = asked; fence++; }
        if (loseClaimAnswer) throw http.ClientException('lost');
        return json(state);
      case ('POST', '$base/release'):
        final body = jsonDecode(request.body) as Map;
        final released = account == me && sessionId == body['sessionId'] && '$fence' == body['fence'];
        if (released) free();
        return json({'released': released});
      case ('POST', '/v1/communities/$c/rides/$r/voice/token'):
        if (!voice) return json({'statusCode': 503}, 503);
        final asked = (jsonDecode(request.body) as Map)['sessionId'] as String;
        final publish = account == me && sessionId == asked;
        return json({'appId': '0123456789abcdef0123456789abcdef', 'channel': 'ride-$r', 'uid': 7, 'token': 'voice',
          'canPublish': publish, 'expiresAt': '2099-01-01T00:00:00.000Z', 'publishUntil': publish ? '2099-01-01T00:00:00.000Z' : null});
    }
    return json({'statusCode': 404}, 404);
  }));
}

/// A voice engine that connects at once and records what the screen asks of it.
class FakeVoice implements VoiceTransport {
  final events$ = StreamController<VoiceEvent>.broadcast();
  final log = <String>[];
  bool microphone = true;

  @override
  Stream<VoiceEvent> get events => events$.stream;

  @override
  Future<bool> requestMicrophone() async {
    log.add('microphone');
    return microphone;
  }

  @override
  Future<void> join(VoiceToken token) async {
    log.add('join');
    events$.add(const VoiceConnected());
  }

  @override
  Future<void> renew(VoiceToken token) async => log.add(token.canPublish ? 'publish' : 'listen');

  @override
  Future<void> setTalking(bool talking) async => log.add(talking ? 'talk' : 'mute');

  @override
  Future<void> leave() async => log.add('leave');
}

PttController controller(Floor floor, {CommunityRole role = CommunityRole.member}) => PttController(api: floor.api(),
  communityId: c, rideId: r, role: role, sessionId: session, interval: const Duration(hours: 1));

void main() {
  test('takes the floor with this screen\'s session and gives it back on tap to stop', () async {
    final floor = Floor();
    final ptt = controller(floor);
    await ptt.refresh();
    expect(ptt.phase, PttPhase.idle);
    expect(ptt.canTalk, isTrue);

    await ptt.talk();
    expect(ptt.phase, PttPhase.speaking);
    expect(floor.bodies.last, {'sessionId': session});
    expect(ptt.held, const FloorControl(sessionId: session, fence: '1'));
    expect(ptt.holder!.mine, isTrue);

    await ptt.stop();
    expect(floor.calls, contains('POST $base/release'));
    expect(floor.bodies[floor.calls.indexOf('POST $base/release')], {'sessionId': session, 'fence': '1'});
    expect(ptt.phase, PttPhase.idle);
    expect(floor.account, isNull);
    ptt.dispose();
  });

  test('shows who has the floor; only a Leader or Co-leader may interrupt a Member, and peers wait', () async {
    final floor = Floor()..hold(member, 'Member');
    final asMember = controller(floor);
    await asMember.refresh();
    expect(asMember.phase, PttPhase.listening);
    expect(asMember.holder!.accountId, member);
    expect(asMember.canTalk, isFalse);
    await asMember.talk();
    expect(floor.calls.where((call) => call.endsWith('/claim')), isEmpty);
    asMember.dispose();

    floor.myRole = 'Leader';
    final asLeader = controller(floor, role: CommunityRole.leader);
    await asLeader.refresh();
    expect(asLeader.canInterrupt, isTrue);
    await asLeader.talk();
    expect(asLeader.phase, PttPhase.speaking);
    expect(floor.account, me);
    asLeader.dispose();
    await pumpEventQueue();

    floor.hold(leader, 'Co-leader');
    final peer = controller(floor, role: CommunityRole.leader);
    await peer.refresh();
    expect(peer.phase, PttPhase.listening);
    expect(peer.canInterrupt, isFalse);
    expect(peer.canTalk, isFalse);
    peer.dispose();
  });

  test('a Member who is interrupted sees by whom, and can talk again once the floor is free', () async {
    final floor = Floor();
    final ptt = controller(floor);
    await ptt.refresh();
    await ptt.talk();
    expect(ptt.phase, PttPhase.speaking);

    floor.hold(leader, 'Leader');
    await ptt.refresh();
    expect(ptt.phase, PttPhase.preempted);
    expect(ptt.interruptedBy, CommunityRole.leader);
    expect(ptt.held, isNull);
    expect(ptt.canTalk, isFalse);

    floor.free();
    await ptt.refresh();
    expect(ptt.phase, PttPhase.idle);
    expect(ptt.interruptedBy, isNull);
    ptt.dispose();
    await pumpEventQueue();
    // The interrupted claim was never released again: its fence no longer matches.
    expect(floor.calls.where((call) => call.endsWith('/release')), isEmpty);
  });

  test('a claim whose answer is lost is settled by the next check', () async {
    final floor = Floor()..loseClaimAnswer = true;
    final ptt = controller(floor);
    await ptt.refresh();
    await ptt.talk();
    // The claim reached the server: the check that follows shows this screen has the floor.
    expect(ptt.phase, PttPhase.speaking);
    expect(ptt.problem, isNull);
    expect(ptt.held!.sessionId, session);
    ptt.dispose();
    await pumpEventQueue();
    expect(floor.account, isNull, reason: 'closing gives back the floor that the lost answer would have reported');

    final unreached = Floor();
    final other = controller(unreached);
    await other.refresh();
    unreached.offline = true;
    await other.talk();
    expect(other.phase, PttPhase.disconnected);
    expect(other.problem, 'Groupify did not answer, so it is not known whether you have the floor. Checking…');
    unreached.offline = false;
    await other.refresh();
    expect(other.phase, PttPhase.idle);
    expect(other.problem, 'You do not have the floor. Tap to talk to try again.');
    other.dispose();
  });

  test('a busy floor answers the claim with who has it', () async {
    final floor = Floor();
    final ptt = controller(floor);
    await ptt.refresh();
    floor.hold(leader, 'Leader');
    await ptt.talk();
    expect(ptt.phase, PttPhase.listening);
    expect(ptt.holder!.accountId, leader);
    expect(ptt.problem, 'Someone else has the floor. Wait until it is free.');
    ptt.dispose();
  });

  test('a floor held from another session is shown, never released on close, and can be given back', () async {
    final floor = Floor()..hold(me, 'Member', withSession: earlier);
    final first = controller(floor);
    await first.refresh();
    expect(first.phase, PttPhase.elsewhere);
    first.dispose();
    await pumpEventQueue();
    expect(floor.calls.where((call) => call.endsWith('/release')), isEmpty);
    expect(floor.account, me);

    final second = controller(floor);
    await second.refresh();
    await second.stop();
    expect(floor.bodies[floor.calls.lastIndexOf('POST $base/release')], {'sessionId': earlier, 'fence': '1'});
    expect(second.phase, PttPhase.idle);
    second.dispose();
  });

  test('leaving the app or closing the screen gives the floor back', () async {
    final floor = Floor();
    final ptt = controller(floor);
    ptt.start();
    await pumpEventQueue();
    await ptt.talk();
    expect(floor.account, me);

    ptt.pause();
    await pumpEventQueue();
    expect(floor.account, isNull);
    expect(ptt.notice, 'Groupify left the screen, so your floor was given back.');
    expect(ptt.phase, PttPhase.loading);

    ptt.start();
    await pumpEventQueue();
    expect(ptt.phase, PttPhase.idle);
    await ptt.talk();
    ptt.dispose();
    await pumpEventQueue();
    expect(floor.account, isNull);
  });

  test('a failed check says so, and a closed ride stops push-to-talk', () async {
    final floor = Floor()..status = 503;
    final ptt = controller(floor);
    await ptt.refresh();
    expect(ptt.phase, PttPhase.disconnected);
    expect(ptt.statusError!.kind, ApiFailure.unavailable);

    floor.status = 409;
    await ptt.refresh();
    expect(ptt.phase, PttPhase.closed);
    expect(ptt.closed, 'This ride has ended, so push-to-talk is closed.');
    final calls = floor.calls.length;
    await ptt.refresh();
    expect(floor.calls.length, calls, reason: 'nothing is checked once the ride is closed');
    ptt.dispose();
  });

  test('floor answers are checked before they are believed', () async {
    Future<Object?> answer(Map<String, Object?> body, Future<Object?> Function(ApiClient api) call) async {
      final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((_) async => json(body)));
      try {
        return await call(api);
      } on ApiException catch (error) {
        return error.kind;
      }
    }
    final holder = {'accountId': me, 'role': 'Member', 'claimedAt': claimedAt, 'control': {'sessionId': session, 'fence': '3'}};
    expect(await answer({'rideId': r, 'speaker': holder}, (api) => api.claimFloor(c, r, session)), isA<FloorHolder>());
    for (final body in [
      {'rideId': c, 'speaker': holder},
      {'rideId': r, 'speaker': {...holder, 'control': {'sessionId': earlier, 'fence': '3'}}},
      {'rideId': r, 'speaker': {...holder, 'control': {'sessionId': session, 'fence': '0'}}},
      {'rideId': r, 'speaker': {...holder, 'control': {'sessionId': session, 'fence': 3}}},
      {'rideId': r, 'speaker': {...holder, 'role': 'Admin'}},
      {'rideId': r, 'speaker': null},
    ]) {
      expect(await answer(body, (api) => api.claimFloor(c, r, session)), ApiFailure.protocol, reason: '$body');
    }
    expect(await answer({'rideId': r, 'speaker': {...holder, 'control': null}}, (api) => api.floor(c, r)), isA<FloorHolder>());
    expect(await answer({'released': 'yes'}, (api) => api.releaseFloor(c, r, const FloorControl(sessionId: session, fence: '3'))),
      ApiFailure.protocol);
  });

  group('PTT screen', () {
    Future<Floor> open(WidgetTester tester, {Floor? floor, CommunityRole role = CommunityRole.member,
        Duration interval = const Duration(hours: 1), VoiceTransport? voice}) async {
      final server = floor ?? Floor();
      await tester.binding.setSurfaceSize(const Size(430, 932));
      await tester.pumpWidget(AuthScope(auth: AuthController(api: server.api()), child: MaterialApp(theme: buildTheme(),
        home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(child: const Text('Open'), onPressed: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PttScreen(communityId: c, rideId: r,
            rideTitle: 'Sunday Hills Ride', role: role, interval: interval, voice: voice))))))))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('says voice is not connected, takes the floor on tap and gives it back on the second tap', (tester) async {
      final floor = await open(tester);
      expect(find.text('Group channel'), findsOneWidget);
      expect(find.text('Sunday Hills Ride'), findsOneWidget);
      expect(find.text('Voice not connected'), findsOneWidget);
      expect(find.text('The channel is open'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\d+ connected')), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Tap to talk'));
      await tester.pumpAndSettle();
      expect(find.text('You have the floor'), findsOneWidget);
      expect(find.text('Voice is not connected yet, so riders do not hear you. Tap to stop when you are done.'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Tap to stop'), findsOneWidget);
      expect(find.text('Release to stop'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Tap to stop'));
      await tester.pumpAndSettle();
      expect(find.text('The channel is open'), findsOneWidget);
      expect(floor.account, isNull);
    });

    testWidgets('with a voice service it listens on open, sends the microphone only while holding the floor, and leaves on close',
        (tester) async {
      final voice = FakeVoice();
      final floor = await open(tester, voice: voice);
      expect(find.text('Voice connected'), findsOneWidget);
      expect(find.text('Voice not connected'), findsNothing);
      expect(find.text('Take the floor to talk. Riders with this screen open hear you.'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\d+ (connected|listening)')), findsNothing, reason: 'no invented listener count');
      expect(voice.log, ['join']);

      await tester.tap(find.widgetWithText(FilledButton, 'Tap to talk'));
      await tester.pumpAndSettle();
      expect(voice.log, ['join', 'microphone', 'publish', 'talk']);
      expect(find.text('You are on air'), findsOneWidget);
      expect(find.text('Riders with this screen open hear you. Tap to stop when you are done.'), findsOneWidget);

      voice.events$.add(const VoiceLevel(remote: -1, local: 255));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Tap to stop'));
      await tester.pumpAndSettle();
      expect(voice.log.last, 'mute');
      expect(floor.account, isNull);
      expect(find.text('Voice connected'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(voice.log.last, 'leave');
    });

    testWidgets('a refused microphone keeps the floor free and says why', (tester) async {
      final voice = FakeVoice()..microphone = false;
      final floor = await open(tester, voice: voice);
      await tester.tap(find.widgetWithText(FilledButton, 'Tap to talk'));
      await tester.pumpAndSettle();
      expect(floor.calls.where((call) => call.endsWith('/claim')), isEmpty);
      expect(find.textContaining('needs the microphone'), findsOneWidget);
      expect(voice.log, isNot(contains('talk')));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('without a voice service on the server the screen stays floor control only', (tester) async {
      final voice = FakeVoice();
      await open(tester, floor: Floor()..voice = false, voice: voice);
      expect(find.text('Voice not connected'), findsOneWidget);
      expect(find.text('Take the floor to go first. It holds your turn, but does not carry sound yet.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Tap to talk'));
      await tester.pumpAndSettle();
      expect(voice.log, isEmpty, reason: 'no microphone is asked for when nothing would be sent');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('a Member waits while another rider has the floor; a Leader can interrupt a Member', (tester) async {
      await open(tester, floor: Floor()..hold(member, 'Member'));
      expect(find.text('Rider ·beef has the floor'), findsOneWidget);
      expect(find.text('Wait until it is free.'), findsOneWidget);
      final wait = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Wait for the floor'));
      expect(wait.onPressed, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      final floor = await open(tester, floor: Floor(myRole: 'Leader')..hold(member, 'Member'), role: CommunityRole.leader);
      expect(find.text('As a Leader you can interrupt a Member.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Interrupt and talk'));
      await tester.pumpAndSettle();
      expect(find.text('You have the floor'), findsOneWidget);
      expect(floor.account, me);

      // Closing the screen gives the floor back.
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(floor.account, isNull);
    });

    testWidgets('shows "Interrupted by Leader" when a Leader takes the floor', (tester) async {
      final floor = await open(tester, interval: const Duration(seconds: 2));
      await tester.tap(find.widgetWithText(FilledButton, 'Tap to talk'));
      await tester.pumpAndSettle();
      expect(find.text('You have the floor'), findsOneWidget);

      floor.hold(leader, 'Leader');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('Interrupted by Leader'), findsOneWidget);
      expect(find.text('Rider ·abcd took the floor. You can talk again when it is free.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Wait for the floor')).onPressed, isNull);

      floor.free();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('The channel is open'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(floor.calls.where((call) => call.endsWith('/release')), isEmpty, reason: 'the interrupted claim is over');
    });
  });
}
