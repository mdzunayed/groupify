import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/groups_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/invite_sheets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const joinedId = '77777777-7777-4777-8777-777777777777';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A community with no code at first; codes are handed out in turn, and joining knows one code.
class InviteServer {
  InviteServer({this.role = 'Leader'});
  final String role;
  final requests = <String>[];
  final joins = <String>[];
  Map<String, Object>? live;
  var codes = ['7K4QM2XP', 'H9RT3WZB'];

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    requests.add('${request.method} ${request.url.path}');
    switch ((request.method, request.url.path)) {
      case ('POST', '/v1/accounts/bootstrap'):
        return json({'accountId': '33333333-3333-4333-8333-333333333333'});
      case ('GET', '/v1/me/communities'):
        return json({'communities': [], 'nextCursor': null});
      case ('GET', '/v1/communities/$c/invite'):
        return json({'invite': live});
      case ('POST', '/v1/communities/$c/invite'):
        live = {'code': codes.removeAt(0), 'expiresAt': '2026-12-31T04:00:00.000Z'};
        return json(live!, 201);
      case ('DELETE', '/v1/communities/$c/invite'):
        live = null;
        return http.Response('', 204);
      case ('POST', '/v1/invites/join'):
        final code = (jsonDecode(request.body) as Map)['code'] as String;
        joins.add(code);
        if (code == '7K4QM2XP') return json({'id': joinedId, 'name': 'Sunday Riders', 'role': 'Member', 'alreadyMember': false});
        if (code == 'ZZZZZZZZ') return json({'statusCode': 429}, 429);
        return json({'statusCode': 404, 'message': 'Invite code is not valid'}, 404);
      case ('GET', final String path) when path.startsWith('/v1/communities/'):
        if (path.endsWith('/rides') || path.endsWith('/history')) return json({'role': role, 'rides': [], 'nextCursor': null});
        if (path.endsWith('/stats')) return json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null});
        if (path.endsWith('/members')) return json({'members': [], 'nextCursor': null});
    }
    return json({'statusCode': 404}, 404);
  }));
}

Future<void> open(WidgetTester tester, ApiClient api, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

void main() {
  test('codes are shown in two groups of four and typed without case or dashes', () {
    final invite = Invite.fromJson({'code': '7K4QM2XP', 'expiresAt': '2026-12-31T04:00:00.000Z'});
    expect(invite.display, '7K4Q-M2XP');
    expect(() => Invite.fromJson({'code': '7k4q', 'expiresAt': '2026-12-31T04:00:00.000Z'}), throwsFormatException);
    const formatter = InviteCodeFormatter();
    String typed(String text) => formatter.formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text)).text;
    expect(typed('7k4q'), '7K4Q');
    expect(typed('7k4qm2'), '7K4Q-M2');
    expect(typed('7k4q m2xp!'), '7K4Q-M2XP');
    expect(typed('7K4QM2XPAB'), '7K4Q-M2XP');
  });

  testWidgets('a Leader makes, shares, replaces and turns off the code', (tester) async {
    final server = InviteServer();
    final shared = <String>[];
    final community = Community(id: c, name: 'Sunday Riders', role: CommunityRole.leader);
    await open(tester, server.api(), Builder(builder: (context) => Center(child: TextButton(
      onPressed: () => showInviteSheet(context, community: community, share: (text) async => shared.add(text)),
      child: const Text('Open')))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('No invite code yet'), findsOneWidget);
    await tester.tap(find.text('Make a code'));
    await tester.pumpAndSettle();
    expect(find.text('7K4Q-M2XP'), findsOneWidget);
    expect(find.textContaining('Works until'), findsOneWidget);
    expect(find.bySemanticsLabel('Invite code 7 K 4 Q M 2 X P'), findsOneWidget);

    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(shared.single, startsWith('Join Sunday Riders on Groupify with the code 7K4Q-M2XP.'));

    await tester.tap(find.text('New code'));
    await tester.pumpAndSettle();
    expect(find.textContaining('The code 7K4Q-M2XP stops working'), findsOneWidget);
    await tester.tap(find.text('Make a new code'));
    await tester.pumpAndSettle();
    expect(find.text('H9RT-3WZB'), findsOneWidget);

    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off').last);
    await tester.pumpAndSettle();
    expect(find.text('No invite code yet'), findsOneWidget);
    expect(server.requests.where((r) => r.contains('/invite')), [
      'GET /v1/communities/$c/invite', 'POST /v1/communities/$c/invite', 'POST /v1/communities/$c/invite',
      'DELETE /v1/communities/$c/invite',
    ]);
  });

  testWidgets('Leaders find Invite riders on the community and on a lone Members tab', (tester) async {
    final leader = InviteServer();
    await open(tester, leader.api(), CommunityScreen(community: Community(id: c, name: 'Sunday Riders', role: CommunityRole.leader)));
    expect(find.text('Invite riders'), findsOneWidget);
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();
    expect(find.text('Bring your riders in'), findsOneWidget);
    await tester.tap(find.text('Invite riders'));
    await tester.pumpAndSettle();
    expect(find.text('No invite code yet'), findsOneWidget);
  });

  testWidgets('Members have no Invite riders', (tester) async {
    await open(tester, InviteServer(role: 'Member').api(),
      CommunityScreen(community: Community(id: c, name: 'Sunday Riders', role: CommunityRole.member)));
    expect(find.text('Invite riders'), findsNothing);
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();
    expect(find.text('Bring your riders in'), findsNothing);
  });

  testWidgets('a rider joins with a code from Groups and lands in the community', (tester) async {
    final server = InviteServer(role: 'Member');
    await open(tester, server.api(), const GroupsScreen());
    expect(find.text('Have a code? Join a community'), findsOneWidget);
    await tester.tap(find.byTooltip('Join with a code'));
    await tester.pumpAndSettle();
    expect(find.text('Join a community'), findsOneWidget);
    final join = find.widgetWithText(FilledButton, 'Join');
    expect(tester.widget<FilledButton>(join).onPressed, isNull, reason: 'a code has eight characters');

    await tester.enterText(find.byType(TextField), 'abcd-2345');
    await tester.pump();
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.textContaining('That code does not work'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzzzzzzz');
    await tester.pump();
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(find.text('Too many wrong codes. Wait 15 minutes, then try again.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '7k4q m2xp');
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '7K4Q-M2XP');
    await tester.tap(join);
    await tester.pumpAndSettle();
    expect(server.joins, ['ABCD2345', 'ZZZZZZZZ', '7K4QM2XP']);
    expect(find.text('You joined Sunday Riders.'), findsOneWidget);
    expect(find.byType(CommunityScreen), findsOneWidget);
    expect(find.text('Sunday Riders'), findsWidgets);
  });
}
