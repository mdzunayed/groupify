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
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const mountain = '11111111-1111-4111-8111-111111111111';
const city = '55555555-5555-4555-8555-555555555555';
const created = '66666666-6666-4666-8666-666666666666';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// Mountain Riders (the rider is a Member) and City Cyclists (the rider leads it). The first create is lost on the way.
class GroupsServer {
  final createKeys = <String?>[];
  final createNames = <String>[];

  ApiClient api() => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
    switch ((request.method, request.url.path)) {
      case ('POST', '/v1/accounts/bootstrap'):
        return json({'accountId': '33333333-3333-4333-8333-333333333333'});
      case ('GET', '/v1/me/communities'):
        return json({'communities': [
          {'id': mountain, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 248},
          {'id': city, 'name': 'City Cyclists', 'role': 'Leader', 'memberCount': 3},
        ], 'nextCursor': null});
      case ('POST', '/v1/communities'):
        createKeys.add(request.headers['Idempotency-Key']);
        createNames.add((jsonDecode(request.body) as Map<String, dynamic>)['name'] as String);
        if (createKeys.length == 1) throw http.ClientException('connection reset');
        return json({'id': created, 'name': 'Sunday Switchbacks', 'role': 'Leader'}, 201);
      case ('GET', final String path) when path.startsWith('/v1/communities/'):
        if (path.endsWith('/rides') || path.endsWith('/history')) return json({'role': 'Member', 'rides': [], 'nextCursor': null});
        if (path.endsWith('/statistics')) return json({'completedRides': 0, 'totalDurationSeconds': 0});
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
  testWidgets('Groups shows each community\'s patch, and the role only where the rider leads', (tester) async {
    await open(tester, GroupsServer().api(), const GroupsScreen());
    expect(find.bySemanticsLabel('Mountain Riders patch'), findsNothing, reason: 'the card label names the community once');
    expect(find.text('Leader'), findsOneWidget);
    expect(find.text('Member'), findsNothing);
    expect(find.bySemanticsLabel('City Cyclists, 3 members'), findsOneWidget);
  });

  testWidgets('Discover says plainly that it is not built yet, and offers to start a community (page 18)', (tester) async {
    await open(tester, GroupsServer().api(), const GroupsScreen());
    await tester.tap(find.text('Discover'));
    await tester.pumpAndSettle();
    expect(find.text('New roads are coming soon.'), findsOneWidget);
    expect(find.text('Until then, start a community of your own and plan its first ride.'), findsOneWidget);
    expect(find.text('Mountain Riders'), findsNothing, reason: 'no community is invented or listed as discoverable');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Create a community'));
    await tester.pumpAndSettle();
    expect(find.text('Start a community'), findsOneWidget);
  });

  testWidgets('a failed create keeps the name, says so, and Retry sends the same key', (tester) async {
    final server = GroupsServer();
    await open(tester, server.api(), const GroupsScreen());
    await tester.tap(find.byTooltip('Create a community'));
    await tester.pumpAndSettle();
    expect(find.text('Start a community'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Community name'), 'Sunday Switchbacks');
    await tester.tap(find.widgetWithText(FilledButton, 'Create community'));
    await tester.pumpAndSettle();

    expect(find.text('That did not go through.'), findsOneWidget);
    expect(find.textContaining('Your name is kept, and retrying will not create it twice.'), findsOneWidget);
    expect(find.text('Sunday Switchbacks'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(server.createKeys, hasLength(2));
    expect(server.createKeys[1], server.createKeys[0]);
    expect(server.createNames, ['Sunday Switchbacks', 'Sunday Switchbacks']);
  });

  testWidgets('"Joined" on a community is a status label, not a button (4.10)', (tester) async {
    await open(tester, GroupsServer().api(), CommunityScreen(community: Community(id: mountain, name: 'Mountain Riders',
      role: CommunityRole.member, memberCount: 248)));
    expect(find.widgetWithText(OutlinedButton, 'Joined'), findsNothing);
    expect(tester.getSemantics(find.bySemanticsLabel('Joined. You are a Member of this community')),
      isSemantics(isButton: false, label: 'Joined. You are a Member of this community'));
    expect(find.bySemanticsLabel('Mountain Riders patch'), findsOneWidget);
    // Members keep "My Rides"; only Leaders and Co-leaders see Plan Ride.
    expect(find.widgetWithText(OutlinedButton, 'My Rides'), findsOneWidget);
    expect(find.text('Plan Ride'), findsNothing);
  });
}
