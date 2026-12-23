import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/main.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/screens/account_closure_screen.dart';
import 'package:groupify/screens/community_screen.dart';
import 'package:groupify/screens/create_ride_screen.dart';
import 'package:groupify/screens/groups_screen.dart';
import 'package:groupify/screens/home_screen.dart';
import 'package:groupify/screens/profile_screen.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/rides_screen.dart';
import 'package:groupify/screens/saved_routes_screen.dart';
import 'package:groupify/screens/settings_screen.dart';
import 'package:groupify/screens/sign_in_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/route_preview.dart';
import 'package:material_ui/material_ui.dart';

import 'account_test.dart' as account;
import 'counts_test.dart' as counts;
import 'description_test.dart' as describe;
import 'going_test.dart' as going;
import 'groups_test.dart' as groups;
import 'home_test.dart' as home;
import 'live_restyle_test.dart' as live;
import 'names_test.dart' as names;
import 'profile_restyle_test.dart' as profile;
import 'ride_details_test.dart' as details;
import 'saved_routes_test.dart' as routes;

/// A small phone with large system text: nothing may overflow (overflow throws in tests).
Future<void> small(WidgetTester tester, ApiClient api, Widget screen, {bool scroll = true,
    Brightness brightness = Brightness.light}) async {
  await tester.binding.setSurfaceSize(const Size(320, 568));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // Each call is its own screen: nothing carries over from the previous one.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(AuthScope(auth: AuthController(api: api), child: MaterialApp(theme: buildTheme(brightness),
    builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)), child: child!),
    home: ShellScope(select: (_, {rides}) {}, child: screen is RideScreen ? screen : Scaffold(body: screen,
      bottomNavigationBar: GroupifyTabBar(current: AppTab.home, onSelect: (_) {}))))));
  await tester.pumpAndSettle();
  if (scroll) {
    // Every part of the page is laid out once on the way down.
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
  }
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('Home fits a small phone with large text, live or not', (tester) async {
    await small(tester, counts.api(), const HomeScreen());
  });

  testWidgets('every Home poster and the locked SOS sheet fit a small phone with large text, light and dark', (tester) async {
    for (final brightness in Brightness.values) {
      await small(tester, home.api(joinedLive: true), const HomeScreen(), brightness: brightness);
      await small(tester, home.api(session401: true), const HomeScreen(), brightness: brightness);
      await small(tester, home.api(), const HomeScreen(), brightness: brightness, scroll: false);
      await tester.scrollUntilVisible(find.text('SOS'), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('SOS'));
      await tester.pumpAndSettle();
      expect(find.text('SOS works on live rides'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Discover and the description sheet fit a small phone with large text, light and dark', (tester) async {
    for (final brightness in Brightness.values) {
      await small(tester, groups.GroupsServer().api(), const GroupsScreen(), brightness: brightness, scroll: false);
      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Create a community'), 200, scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);

      await small(tester, describe.api([]), CommunityScreen(community: Community(id: describe.c, name: 'Mountain Riders',
        role: CommunityRole.leader, description: describe.about)), brightness: brightness, scroll: false);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit description'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Remove description'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Ride details fits a small phone with large text: live, planned and finished', (tester) async {
    await small(tester, names.api([]), RideScreen(community: names.community, rideId: names.live));
    await small(tester, details.api([]), RideScreen(community: details.community, rideId: going.planned));
    await small(tester, names.api([]), RideScreen(community: names.community, rideId: names.done));
  });

  testWidgets('Rides search, Ride details and Who is riding? fit a small phone with large text, light and dark', (tester) async {
    for (final brightness in Brightness.values) {
      await small(tester, counts.api(), const RidesScreen(), brightness: brightness, scroll: false);
      await tester.tap(find.byTooltip('Search rides'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'hill');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Search covers the rides already loaded on this phone.'), 200,
        scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);

      await small(tester, names.api([]), RideScreen(community: names.community, rideId: names.live), brightness: brightness);
      await small(tester, details.api([]), RideScreen(community: details.community, rideId: going.planned), brightness: brightness);

      final leads = [Community(id: counts.mountain, name: 'Mountain Riders', role: CommunityRole.leader),
        Community(id: counts.city, name: 'Weekend Bikers on the Long Coast Road', role: CommunityRole.coLeader)];
      // The whole Create Ride form, then the community sheet from it.
      await small(tester, counts.api(), CreateRideScreen(communities: leads, initial: leads.first), brightness: brightness);
      await small(tester, counts.api(), CreateRideScreen(communities: leads, initial: leads.first), brightness: brightness,
        scroll: false);
      await tester.ensureVisible(find.text('Mountain Riders'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mountain Riders'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Choose Mountain Riders'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the Start Ride sheet fits a small phone with large text', (tester) async {
    await small(tester, details.api([]), RideScreen(community: details.community, rideId: going.planned), scroll: false);
    await tester.tap(find.widgetWithText(FilledButton, 'Start Ride'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to roll out?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the live ride, every tab, the SOS confirm and the SOS screen fit a small phone with large text', (tester) async {
    await live.openAt(tester, live.api(sos: true), size: const Size(320, 568), scale: 1.6);
    expect(tester.takeException(), isNull);
    for (final tab in ['Participants', 'Ride Info', 'Navigation']) {
      await tester.ensureVisible(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.text('Send SOS to your ride?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Send SOS'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send SOS'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Close'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await live.close(tester);
  });

  testWidgets('Profile, Settings, Saved Routes and Delete account fit a small phone with large text', (tester) async {
    final groups = [
      {'id': '44444444-4444-4444-8444-444444444444', 'name': 'Mountain Riders', 'role': 'Leader'},
      {'id': '55555555-5555-4555-8555-555555555555', 'name': 'City Cyclists', 'role': 'Member'},
    ];
    await small(tester, profile.Server(communities: groups).api(), const ProfileScreen());
    await small(tester, profile.Server().api(), SettingsScreen(pickPhoto: () async => null, lifecycle: true));
    await small(tester, profile.Server().api(), const SavedRoutesScreen());
    await small(tester, profile.Server().api(), const AccountClosureScreen(closure: AccountClosure.delete));
  });

  testWidgets('Profile, Settings, Saved Routes and the delete sheet fit a small phone with large text in dark', (tester) async {
    final groups = [
      {'id': '44444444-4444-4444-8444-444444444444', 'name': 'Mountain Riders', 'role': 'Leader'},
      {'id': '55555555-5555-4555-8555-555555555555', 'name': 'City Cyclists', 'role': 'Member'},
    ];
    await small(tester, profile.Server(communities: groups).api(), const ProfileScreen(), brightness: Brightness.dark);
    await small(tester, profile.Server().api(), SettingsScreen(pickPhoto: () async => null, lifecycle: true),
      brightness: Brightness.dark);
    await small(tester, routes.RouteServer(routes: [routes.saved(routes.loop, 'Sunday Hills Loop on the Long Coast Road')]).api(),
      const SavedRoutesScreen(), brightness: Brightness.dark, scroll: false);
    // The road credit is asked for by the map data's terms: it is shown whole, under the drawing, not cut off.
    final credit = find.text('Road by Geoapify · © OpenStreetMap contributors');
    await tester.ensureVisible(credit);
    expect(tester.getRect(credit).right, lessThanOrEqualTo(320));
    final drawing = find.descendant(of: find.byType(RoutePreview), matching: find.byType(ClipRRect)).first;
    expect(tester.getRect(credit).top, greaterThanOrEqualTo(tester.getRect(drawing).bottom));
    await tester.tap(find.byTooltip('Delete Sunday Hills Loop on the Long Coast Road'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Keep it'), 200, scrollable: find.byType(Scrollable).last);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Welcome, log in, the code sheet and the failed session check fit a small phone with large text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FlutterSecureStorage.setMockInitialValues({});
    final server = account.AuthServer();
    late final AuthController auth;
    auth = AuthController(api: server.api(() => auth.token));
    Widget scaled(Widget child) => MediaQuery(data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6)),
      child: child);
    await tester.pumpWidget(scaled(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)), child: child!),
      home: const SignInScreen(lifecycle: true)))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.textContaining('Already have an account?'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Already have an account?'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The big headline pushes the form down at this size, so each field is scrolled to first.
    for (final (label, value) in [('Username', 'zunayed'), ('Password', account.password)]) {
      await tester.scrollUntilVisible(find.widgetWithText(TextField, label), 200, scrollable: find.byType(Scrollable).first);
      await tester.enterText(find.widgetWithText(TextField, label), value);
    }
    await tester.scrollUntilVisible(find.widgetWithText(FilledButton, 'Send OTP'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your code'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final down = AuthController(api: server.api(() => null))..status = AuthStatus.unavailable;
    await tester.pumpWidget(scaled(GroupifyApp(auth: down)));
    await tester.pump();
    expect(find.text('Unable to check your session.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('register, log in, recover and the code sheet fit a small phone with large text in dark', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FlutterSecureStorage.setMockInitialValues({});
    final server = account.AuthServer();
    late final AuthController auth;
    auth = AuthController(api: server.api(() => auth.token));
    await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(Brightness.dark),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)), child: child!),
      home: const SignInScreen(lifecycle: true))));
    await tester.pumpAndSettle();
    Future<void> open(String text) async {
      await tester.scrollUntilVisible(find.text(text, findRichText: true), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text(text, findRichText: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: text);
    }
    Future<void> scrollDown() async {
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }
    await open('Get Started');
    expect(find.text('Join the ride.'), findsOneWidget);
    await scrollDown();
    await open('Already have an account? Log in');
    await open('Recover a deactivated account');
    // The list keeps its place when the form changes, so the headline is scrolled back to.
    await tester.scrollUntilVisible(find.text('Pick up where you left off.'), -200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Pick up where you left off.'), findsOneWidget);
    await scrollDown();
    await open('Back to log in');
    for (final (label, value) in [('Username', 'zunayed'), ('Password', account.password)]) {
      await tester.scrollUntilVisible(find.widgetWithText(TextField, label), 200, scrollable: find.byType(Scrollable).first);
      await tester.enterText(find.widgetWithText(TextField, label), value);
    }
    await tester.scrollUntilVisible(find.widgetWithText(FilledButton, 'Send OTP'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.widgetWithText(FilledButton, 'Send OTP'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
