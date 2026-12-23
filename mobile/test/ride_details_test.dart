import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'going_test.dart' show c, open, planned, ride;

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final community = Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader);

/// The planned ride (or a [state] one) for a Leader, with a two-stop route; records the commands sent.
ApiClient api(List<String> sent, {String state = 'draft', int count = 2}) => ApiClient(baseUrl: 'https://api.test',
  tokenProvider: () => 'token', client: MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'POST' && path.contains('/rides/')) sent.add(path.split('/').last);
    return switch ((request.method, path)) {
      ('POST', '/v1/accounts/bootstrap') => json({'accountId': '33333333-3333-4333-8333-333333333333'}),
      ('GET', '/v1/communities/$c/rides/$planned') => json({'role': 'Leader', 'ride': ride(state, count: count)}),
      ('GET', '/v1/communities/$c/rides/$planned/participants') => json({'participants': [], 'others': count, 'plannedBy': null}),
      ('GET', '/v1/communities/$c/rides/$planned/route') => json({'id': planned, 'communityId': c, 'revision': 1,
        'destination': {'latitude': 24.3, 'longitude': 91.7, 'name': 'Lakeview Point'},
        'breakpoints': [{'latitude': 23.8, 'longitude': 90.4, 'name': 'Riverside Cafe'}]}),
      ('GET', '/v1/communities/$c/rides/$planned/emergencies') => json({'emergencies': [], 'nextCursor': null}),
      ('POST', _) => json({'id': planned}),
      _ => json({'statusCode': 404}, 404),
    };
  }));

void main() {
  testWidgets('Start Ride asks first; "Not yet" sends nothing and "Start Ride" starts it (4.4)', (tester) async {
    final sent = <String>[];
    await open(tester, api(sent), RideScreen(community: community, rideId: planned));

    await tester.tap(find.widgetWithText(FilledButton, 'Start Ride'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to roll out?'), findsOneWidget);
    expect(find.text('2 riders said they are going'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Route saved, \d+ km between stops, 1 breakpoint$')), findsOneWidget);
    expect(find.text('Location stays off until each rider shares it'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Not yet'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to roll out?'), findsNothing);
    expect(sent, isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Start Ride'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(StartRideSheet), matching: find.widgetWithText(FilledButton, 'Start Ride')));
    await tester.pumpAndSettle();
    expect(sent, ['start']);
  });

  testWidgets('beside Start Ride, "I\'m going" is the quiet button (design page 27)', (tester) async {
    await open(tester, api([]), RideScreen(community: community, rideId: planned));
    final going = tester.widget<FilledButton>(find.widgetWithText(FilledButton, "I'm going"));
    expect(going.style!.backgroundColor!.resolve({}), GColors.light.accentSoft);
    expect(going.style!.foregroundColor!.resolve({}), GColors.light.brandText);
    // Start Ride keeps the theme's strong blue.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start Ride')).style, isNull);
  });

  testWidgets('a finished ride says so in a note, not in a disabled button (4.10)', (tester) async {
    await open(tester, api([], state: 'completed', count: 3), RideScreen(community: community, rideId: planned));
    expect(find.text('This ride has finished'), findsOneWidget);
    expect(find.text('Everyone who joined can still see its SOS history.'), findsOneWidget);
    expect(find.ancestor(of: find.text('This ride has finished'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)),
      findsNothing);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('3 riders joined.'), findsOneWidget);
  });
}
