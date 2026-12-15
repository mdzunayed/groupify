import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/screens/create_ride_screen.dart';
import 'package:groupify/theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

final community = Community(id: '11111111-1111-4111-8111-111111111111', name: 'Mountain Riders', role: CommunityRole.leader);

void main() {
  testWidgets('Create Ride asks for a title and a start, then creates the ride with its title and type', (tester) async {
    final posts = <Map<String, dynamic>>[];
    final auth = AuthController(api: ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      posts.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response(jsonEncode({'id': 'r1', 'communityId': community.id, 'mode': 'immediate', 'scheduledFor': null,
        'title': 'Valley Explorer Ride', 'vehicleType': 'bicycle', 'state': 'draft'}), 201, headers: {'content-type': 'application/json'});
    })));
    CreatedRide? created;
    await tester.binding.setSurfaceSize(const Size(430, 1400));
    await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: Builder(builder: (context) => Scaffold(
      body: Center(child: TextButton(child: const Text('Open'), onPressed: () async {
        created = await Navigator.of(context).push(MaterialPageRoute<CreatedRide>(
          builder: (_) => CreateRideScreen(communities: [community], initial: community)));
      })))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Create Ride'));
    await tester.pumpAndSettle();
    expect(find.text('Give the ride a title.'), findsOneWidget);
    expect(find.text('Choose when the ride starts.'), findsOneWidget);
    expect(posts, isEmpty);

    await tester.enterText(find.byType(TextField), '  Valley Explorer Ride ');
    await tester.tap(find.text('Bicycle'));
    await tester.tap(find.text('Choose date & time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('When the group is ready'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create Ride'));
    await tester.pumpAndSettle();

    expect(posts, [{'mode': 'immediate', 'title': 'Valley Explorer Ride', 'vehicleType': 'bicycle'}]);
    expect(created?.rideId, 'r1');
    expect(created?.community.id, community.id);
  });
}
