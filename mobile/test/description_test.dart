import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const about = 'A community for riders who love mountains, long rides, and great company.';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

ApiClient api(List<Object?> puts, {String role = 'Co-leader'}) => ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
  return switch ((request.method, request.url.path)) {
    ('PUT', '/v1/communities/$c/description') => () {
      final text = ((jsonDecode(request.body) as Map)['description'] as String).trim();
      puts.add(text);
      return text.length > 300 ? json({'statusCode': 400}, 400) : json({'id': c, 'description': text.isEmpty ? null : text});
    }(),
    ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
    ('GET', '/v1/communities/$c/rides') => json({'role': role, 'rides': [], 'nextCursor': null}),
    ('GET', '/v1/communities/$c/rides/history') => json({'role': role, 'rides': [], 'nextCursor': null}),
    ('GET', '/v1/communities/$c/rides/history/stats') => json({'completedRides': 0, 'totalDurationSeconds': 0, 'latestRideAt': null}),
    ('GET', '/v1/communities/$c/members') => json({'members': [], 'nextCursor': null}),
    _ => json({'statusCode': 404}, 404),
  };
}));

Future<void> open(WidgetTester tester, ApiClient client, Community community) async {
  await tester.binding.setSurfaceSize(const Size(430, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AuthScope(auth: AuthController(api: client), child: MaterialApp(theme: buildTheme(),
    home: ShellScope(select: (_, {rides}) {}, child: CommunityScreen(community: community)))));
  await tester.pumpAndSettle();
}

void main() {
  test('the description comes with the community list, and may be missing', () {
    expect(Community.fromJson({'id': c, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 3, 'description': about}).description, about);
    expect(Community.fromJson({'id': c, 'name': 'Mountain Riders', 'role': 'Member', 'memberCount': 3, 'description': null}).description, isNull);
  });

  testWidgets('members read the description under the community name and cannot change it', (tester) async {
    await open(tester, api([], role: 'Member'), Community(id: c, name: 'Mountain Riders', role: CommunityRole.member, description: about));
    expect(find.text(about), findsOneWidget);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Edit description'), findsNothing);
    expect(find.text('Add a description'), findsNothing);
  });

  testWidgets('a co-leader writes, changes and removes the description', (tester) async {
    final puts = <Object?>[];
    await open(tester, api(puts), Community(id: c, name: 'Mountain Riders', role: CommunityRole.coLeader));
    // Without a description the page explains what leaders can do here.
    expect(find.text('You can plan rides here and start them when your group is ready.'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a description'));
    await tester.pumpAndSettle();
    expect(find.text('Every member sees this under the community name.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  $about  ');
    await tester.pump();
    expect(find.text('${about.length} / 300'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(puts.last, about);
    expect(find.text(about), findsOneWidget);
    expect(find.text('Description saved.'), findsOneWidget);

    // Too long cannot be sent.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit description'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'x' * 301);
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);

    // Emptying it removes the description.
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.text('Remove description'));
    await tester.pumpAndSettle();
    expect(puts.last, '');
    expect(find.text(about), findsNothing);
  });
}
