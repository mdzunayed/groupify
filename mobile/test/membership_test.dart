import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/groups_screen.dart';
import 'package:groupify/screens/invitations.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mine = '11111111-1111-4111-8111-111111111111';
const night = '22222222-2222-4222-8222-222222222222';
const me = '33333333-3333-4333-8333-333333333333';
const coLeader = '44444444-4444-4444-8444-444444444444';
const rider = '55555555-5555-4555-8555-555555555555';
const leader = '66666666-6666-4666-8666-666666666666';
const code = '7KQ2-M9XD-4TRB-H3WP';

http.Response json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// A rider in Mountain Riders as [role], with a Leader, a Co-leader and a Member besides them. A code joins Dhaka Night
/// Riders, a private community.
class Server {
  Server({this.role = 'Leader', this.leaveStatus = 204, this.codeStatus = 200});
  final String role;
  final int leaveStatus;
  final int codeStatus;
  final calls = <String>[];

  ApiClient client() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    final path = request.url.path;
    calls.add('${request.method} $path');
    Map<String, Object?> member(String id, String name, String role) => {'accountId': id, 'displayName': name, 'role': role, 'photoDigest': null};
    return switch ((request.method, path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': me}),
      ('GET', '/v1/me/communities') => json({'communities': [
        {'id': mine, 'name': 'Mountain Riders', 'role': role, 'memberCount': 4, 'description': null, 'visibility': 'private'},
      ], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/rides' || '/v1/communities/$night/rides') => json({'role': role, 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/rides/history' || '/v1/communities/$night/rides/history') =>
        json({'role': role, 'rides': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/rides/history/stats' || '/v1/communities/$night/rides/history/stats') =>
        json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null}),
      ('GET', '/v1/communities/$mine/members') => json({'members': [
        member(role == 'Leader' ? me : leader, 'Lina', 'Leader'),
        member(role == 'Co-leader' ? me : coLeader, 'Karim', 'Co-leader'),
        member(role == 'Member' ? me : rider, 'Rafi', 'Member'),
      ], 'nextCursor': null}),
      ('GET', '/v1/communities/$night/members') => json({'members': [], 'nextCursor': null}),
      ('GET', '/v1/communities/$mine/announcements' || '/v1/communities/$night/announcements') =>
        json({'announcements': [], 'nextCursor': null}),
      ('POST', '/v1/communities/$mine/leave') => leaveStatus == 204 ? http.Response('', 204) : json({'statusCode': leaveStatus}, leaveStatus),
      ('DELETE', '/v1/communities/$mine/members/$rider') => http.Response('', 204),
      ('POST', '/v1/communities/$mine/invitations') => json({'code': code, 'expiresAt': '2026-12-26T09:00:00.000Z'}, 201),
      ('GET', '/v1/invitations/7KQ2-M9XD-4TRB-H3WP') => codeStatus == 200
          ? json({'communityId': night, 'name': 'Dhaka Night Riders', 'description': 'Friday rides.', 'memberCount': 12,
              'expiresAt': '2026-12-26T09:00:00.000Z', 'joined': false})
          : json({'statusCode': codeStatus}, codeStatus),
      ('POST', '/v1/invitations/7KQ2-M9XD-4TRB-H3WP/accept') => json({'id': night, 'name': 'Dhaka Night Riders', 'role': 'Member',
        'memberCount': 13, 'description': 'Friday rides.', 'visibility': 'private'}),
      _ => json({'statusCode': 404}, 404),
    };
  }));
}

Future<void> open(WidgetTester tester, Server server, Widget screen) async {
  await tester.binding.setSurfaceSize(const Size(430, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final api = server.client();
  await api.bootstrap();
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: Scaffold(body: screen)))));
  await tester.pumpAndSettle();
}

Future<void> menu(WidgetTester tester, String item) async {
  await tester.tap(find.byTooltip('More'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

Community community(String role) => Community.fromJson({'id': mine, 'name': 'Mountain Riders', 'role': role, 'memberCount': 4,
  'visibility': 'private'});

void main() {
  tearDown(() => debugShare = null);

  test('the client leaves, removes, invites and joins with a code on the documented routes', () async {
    final server = Server();
    final api = server.client();
    await api.leaveCommunity(mine);
    await api.removeMember(mine, rider);
    final invitation = await api.createInvitation(mine);
    expect(invitation.code, code);
    expect(invitation.expiresAt.toUtc(), DateTime.utc(2026, 12, 26, 9));
    final invited = await api.previewInvitation(' $code ');
    expect((invited.name, invited.memberCount, invited.joined), ('Dhaka Night Riders', 12, false));
    expect((await api.acceptInvitation(code)).role, CommunityRole.member);
    expect(server.calls, ['POST /v1/communities/$mine/leave', 'DELETE /v1/communities/$mine/members/$rider',
      'POST /v1/communities/$mine/invitations', 'GET /v1/invitations/$code', 'POST /v1/invitations/$code/accept']);
  });

  testWidgets('a Leader invites riders: the code shows with its expiry and Share sends it with directions', (tester) async {
    final shared = <String>[];
    debugShare = (text) async => shared.add(text);
    await open(tester, Server(), CommunityScreen(community: community('Leader')));
    // A Leader cannot leave yet.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Leave community'), findsNothing);
    await tester.tap(find.text('Invite riders'));
    await tester.pumpAndSettle();
    expect(find.text(code), findsOneWidget);
    expect(find.textContaining('Works until Dec 26'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Share'));
    await tester.pumpAndSettle();
    expect(shared.single, startsWith('Join Mountain Riders on Groupify.'));
    expect(shared.single, contains(code));
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await tester.tap(find.text('Copy code'));
    await tester.pumpAndSettle();
    expect(copied, code);
    expect(find.text('Invite code copied.'), findsOneWidget);
  });

  testWidgets('a Leader removes a Member after confirming, but not themselves or another Leader', (tester) async {
    final server = Server();
    await open(tester, server, CommunityScreen(community: community('Leader')));
    await tester.tap(find.text('Members (4)'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove Lina'), findsNothing);
    expect(find.byTooltip('Remove Karim'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove Rafi'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Rafi?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('DELETE /v1/communities/$mine/members/$rider'));
    expect(find.text('Rafi was removed.'), findsOneWidget);
    expect(find.byTooltip('Remove Rafi'), findsNothing);
  });

  testWidgets('a Co-leader may remove only Members', (tester) async {
    await open(tester, Server(role: 'Co-leader'), CommunityScreen(community: community('Co-leader')));
    await tester.tap(find.text('Members (4)'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove Lina'), findsNothing);
    expect(find.byTooltip('Remove Karim'), findsNothing);
    expect(find.byTooltip('Remove Rafi'), findsOneWidget);
  });

  testWidgets('a Member removes no one', (tester) async {
    await open(tester, Server(role: 'Member'), CommunityScreen(community: community('Member')));
    await tester.tap(find.text('Members (4)'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person_remove_outlined), findsNothing);
  });

  testWidgets('a Member leaves after confirming, and the community leaves their list', (tester) async {
    final server = Server(role: 'Member');
    await open(tester, server, const GroupsScreen());
    await tester.tap(find.text('Mountain Riders'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Invite riders'), findsNothing);
    await tester.tap(find.text('Leave community'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Mountain Riders?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Leave'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /v1/communities/$mine/leave'));
    expect(find.text('You left Mountain Riders.'), findsOneWidget);
    expect(find.text('Mountain Riders'), findsNothing);
  });

  testWidgets('a rider with an open SOS is told to resolve it before leaving', (tester) async {
    await open(tester, Server(role: 'Member', leaveStatus: 409), CommunityScreen(community: community('Member')));
    await menu(tester, 'Leave community');
    await tester.tap(find.widgetWithText(TextButton, 'Leave'));
    await tester.pumpAndSettle();
    expect(find.text('Your SOS must be resolved before you leave.'), findsOneWidget);
    expect(find.text('Mountain Riders'), findsOneWidget);
  });

  testWidgets('a rider joins a private community with an invite code from Groups', (tester) async {
    final server = Server(role: 'Member');
    await open(tester, server, const GroupsScreen());
    await tester.tap(find.bySemanticsLabel('Join with an invite code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'short');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('An invite code has 16 letters and numbers.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Join Dhaka Night Riders?'), findsOneWidget);
    expect(find.textContaining('12 members'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Join'));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /v1/invitations/$code/accept'));
    expect(find.text('You joined Dhaka Night Riders.'), findsOneWidget);
  });

  testWidgets('an expired invite code says to ask for a new one', (tester) async {
    await open(tester, Server(codeStatus: 404), const GroupsScreen());
    await tester.tap(find.bySemanticsLabel('Join with an invite code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('This invite code has expired or no longer works. Ask for a new one.'), findsOneWidget);
  });
}
