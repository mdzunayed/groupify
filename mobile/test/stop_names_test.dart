import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/route_editor.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const c = '11111111-1111-4111-8111-111111111111';
const r = '22222222-2222-4222-8222-222222222222';
const base = '/v1/communities/$c/rides/$r';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Future<void> openPlanner(WidgetTester tester, RouteDraft draft) async {
  await tester.binding.setSurfaceSize(const Size(400, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(
    child: RoutePlanner(draft: draft)))));
  await tester.pumpAndSettle();
}

Finder stop(String label) => find.bySemanticsLabel(RegExp('^${RegExp.escape(label)}\\. '));

void main() {
  testWidgets('a stop is named from the stop list, renamed, refused when too long, and its name removed', (tester) async {
    final draft = RouteDraft(destination: const RidePoint(24.3065, 91.7296), breakpoints: const [RidePoint(23.8103, 90.4125)]);
    await openPlanner(tester, draft);
    expect(stop('Breakpoint 1'), findsOneWidget);
    expect(tester.getSemantics(stop('Breakpoint 1')).hint, 'Name this stop');

    await tester.tap(stop('Breakpoint 1'));
    await tester.pumpAndSettle();
    expect(find.text('Name breakpoint 1'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), '  Riverside\tCafe ');
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    expect(draft.breakpoints.single.name, 'Riverside Cafe');
    expect(find.text('Riverside Cafe'), findsOneWidget);
    expect(find.text('Breakpoint 1 · 23.8103, 90.4125'), findsOneWidget);
    expect(tester.getSemantics(stop('Riverside Cafe')).hint, 'Rename this stop');

    await tester.tap(stop('Riverside Cafe'));
    await tester.pumpAndSettle();
    expect(find.text('Rename breakpoint 1'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Riverside Cafe'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'x' * 81);
    await tester.tap(find.text('Save name'));
    await tester.pumpAndSettle();
    expect(find.text('Keep the name to 80 characters.'), findsOneWidget);
    expect(draft.breakpoints.single.name, 'Riverside Cafe');
    await tester.tap(find.text('Remove name'));
    await tester.pumpAndSettle();
    expect(draft.breakpoints.single.name, isNull);
    expect(stop('Breakpoint 1'), findsOneWidget);

    // An empty name leaves an unnamed stop unnamed; dismissing the sheet changes nothing.
    await tester.tap(stop('Destination'));
    await tester.pumpAndSettle();
    expect(find.text('Name the destination'), findsOneWidget);
    expect(find.text('Remove name'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'Lakeview Point');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(draft.destination!.name, 'Lakeview Point');
    expect(find.textContaining('Destination · 24.3065, 91.7296\n'), findsOneWidget);
    await tester.tap(stop('Lakeview Point'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(draft.destination!.name, 'Lakeview Point');
  });

  testWidgets('coordinates can be entered with a name, and a disabled planner offers no naming', (tester) async {
    final draft = RouteDraft();
    await openPlanner(tester, draft);
    await tester.tap(find.text('Enter destination coordinates'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Latitude, longitude'), '24.3065, 91.7296');
    await tester.enterText(find.widgetWithText(TextField, 'Name (optional)'), 'y' * 81);
    await tester.tap(find.text('Set destination'));
    await tester.pumpAndSettle();
    expect(find.text('Keep the name to 80 characters.'), findsOneWidget);
    expect(draft.destination, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Name (optional)'), ' Sreemangal tea garden ');
    await tester.tap(find.text('Set destination'));
    await tester.pumpAndSettle();
    expect(draft.destination!.name, 'Sreemangal tea garden');
    expect(draft.destination!.latitude, 24.3065);

    await tester.tap(find.text('Enter breakpoint coordinates'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Latitude, longitude'), '23.8103, 90.4125');
    await tester.tap(find.text('Add breakpoint'));
    await tester.pumpAndSettle();
    expect(draft.breakpoints.single.name, isNull);

    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(
      child: RouteStopList(draft: draft, enabled: false)))));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(stop('Sreemangal tea garden')).hint, isEmpty);
    await tester.tap(stop('Sreemangal tea garden'));
    await tester.pumpAndSettle();
    expect(find.text('Name the destination'), findsNothing);
  });

  testWidgets('Ride Details lists stops by name and says where the ride goes', (tester) async {
    final api = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      return switch ((request.method, request.url.path)) {
        ('GET', base) => json({'role': 'Leader', 'ride': {'id': r, 'communityId': c, 'mode': 'immediate', 'scheduledFor': null,
          'title': 'Lakeside Loop Ride', 'vehicleType': 'motorcycle', 'state': 'draft', 'createdAt': '2026-12-15T08:00:00.000Z',
          'startedAt': null, 'endedAt': null, 'joined': false}}),
        ('GET', '$base/route') => json({'id': r, 'communityId': c, 'revision': 3,
          'destination': {'latitude': 24.3065, 'longitude': 91.7296, 'name': 'Lakeview Point'},
          'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125, 'name': 'Riverside Cafe'},
            {'latitude': 24.0, 'longitude': 91.0, 'name': null}]}),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(),
      home: RideScreen(community: Community(id: c, name: 'Mountain Riders', role: CommunityRole.leader), rideId: r))));
    await tester.pumpAndSettle();
    expect(find.textContaining('To Lakeview Point'), findsOneWidget);
    // The route line names each stop, with its number and the distance from the stop before (design page 23).
    expect(find.text('Riverside Cafe'), findsOneWidget);
    expect(find.text('Breakpoint 1'), findsOneWidget);
    expect(find.text('Stop 2'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Breakpoint 2 · \d+ km from stop 1$')), findsOneWidget);
    expect(find.text('Lakeview Point'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Destination · \d+ km from stop 2$')), findsOneWidget);
  });
}
