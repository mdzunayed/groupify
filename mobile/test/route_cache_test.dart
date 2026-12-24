import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/api_client.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/auth/auth_controller.dart';
import 'package:groupify/live/route_cache.dart';
import 'package:groupify/main.dart';
import 'package:groupify/live/sos.dart';
import 'package:groupify/screens/live_ride_screen.dart';
import 'package:groupify/screens/ride_screen.dart';
import 'package:groupify/screens/shell.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/map_imagery.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'going_test.dart' show c, planned, ride;
import 'live_ride_test.dart' as live show FakeSource, noSos, r, rideJson;

const account = '99999999-9999-4999-8999-999999999999';
final community = Community(id: c, name: 'Mountain Riders', role: CommunityRole.member);

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> rideAnswer(String state, {String id = planned}) =>
    {'role': 'Member', 'ride': {...ride(state, joined: state == 'active'), 'id': id}};
Map<String, dynamic> routeAnswer({String id = planned}) => {'id': id, 'communityId': c, 'revision': 1,
  'destination': {'latitude': 24.3, 'longitude': 91.7, 'name': 'Lakeview Point'},
  'breakpoints': [{'latitude': 23.8, 'longitude': 90.4, 'name': 'Riverside Cafe'}]};

String rideId(int n) => '22222222-2222-4222-8222-${n.toString().padLeft(12, '0')}';

void main() {
  group('route cache', () {
    test('keeps a ride and its route per account and gives them back', () async {
      final rows = MemoryRouteRows();
      var now = DateTime.utc(2026, 12, 24, 8);
      final cache = RouteCache(rows, clock: () => now);
      await cache.keep(account, c, planned, ride: rideAnswer('active'), route: routeAnswer());
      expect(rows.rows.keys, ['groupify.route.v1.$account.$planned']);
      final copy = await cache.read(account, c, planned);
      expect(copy!.ride.title, 'Hilltop Sunrise Ride');
      expect(copy.role, CommunityRole.member);
      expect(copy.route.destination!.name, 'Lakeview Point');
      expect(copy.savedAt, now.toLocal());
      expect(await cache.read('another-account', c, planned), isNull);
      expect(await cache.read(account, '00000000-0000-4000-8000-000000000000', planned), isNull, reason: 'another community');

      now = now.add(const Duration(days: 31));
      expect(await cache.read(account, c, planned), isNull);
      expect(rows.rows, isEmpty, reason: 'an old copy is removed');
    });

    test('a finished ride is forgotten, a broken row is ignored, and at most 20 rides are kept', () async {
      final rows = MemoryRouteRows();
      var now = DateTime.utc(2026, 12, 24, 8);
      final cache = RouteCache(rows, clock: () => now);
      await cache.keep(account, c, planned, ride: rideAnswer('draft'), route: routeAnswer());
      await cache.keep(account, c, planned, ride: rideAnswer('completed'), route: routeAnswer());
      expect(rows.rows, isEmpty);

      rows.rows['groupify.route.v1.$account.$planned'] = '{not json';
      expect(await cache.read(account, c, planned), isNull);

      for (var n = 1; n <= 22; n++) {
        now = now.add(const Duration(minutes: 1));
        await cache.keep(account, c, rideId(n), ride: rideAnswer('draft', id: rideId(n)), route: routeAnswer(id: rideId(n)));
      }
      expect(rows.rows, hasLength(20));
      expect(rows.rows.containsKey('groupify.route.v1.$account.${rideId(1)}'), isFalse);
      expect(rows.rows.containsKey('groupify.route.v1.$account.${rideId(2)}'), isFalse);
      expect(rows.rows.containsKey('groupify.route.v1.$account.${rideId(22)}'), isTrue);
    });
  });

  testWidgets('Ride Details shows the copy on this phone when Groupify cannot be reached', (tester) async {
    var offline = false;
    final client = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      if (offline) throw http.ClientException('offline');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': account}),
        ('GET', '/v1/communities/$c/rides/$planned') => json(rideAnswer('active')),
        ('GET', '/v1/communities/$c/rides/$planned/participants') => json({'participants': [], 'others': 0, 'plannedBy': null}),
        ('GET', '/v1/communities/$c/rides/$planned/route') => json(routeAnswer()),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final auth = AuthController(api: client)..account = Account(accountId: account, username: 'rafi', displayName: 'Rafi');
    final cache = RouteCache(MemoryRouteRows());
    Future<void> openRide() async {
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(), home: ShellScope(select: (_, {rides}) {},
        child: RideScreen(key: UniqueKey(), community: community, rideId: planned, routeCache: cache)))));
      await tester.pumpAndSettle();
    }
    await tester.binding.setSurfaceSize(const Size(430, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await openRide();
    expect(find.text('Offline: saved on this phone'), findsNothing);
    expect(await cache.read(account, c, planned), isNotNull);

    offline = true;
    await openRide();
    expect(find.text('Offline: saved on this phone'), findsOneWidget);
    expect(find.text('Hilltop Sunrise Ride'), findsWidgets);
    expect(find.text('Ride could not be loaded'), findsNothing);
    final live = find.ancestor(of: find.text('Open Live Ride'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
    expect(tester.widget<ButtonStyleButton>(live).onPressed, isNull, reason: 'actions wait until online');
    expect(find.text('Lakeview Point'), findsWidgets);

    // Without a copy, the screen says the ride could not be loaded, as before.
    await cache.forget(account, planned);
    await openRide();
    expect(find.text('Ride could not be loaded'), findsOneWidget);
  });

  testWidgets('the live ride shows the copy on this phone when Groupify cannot be reached', (tester) async {
    var offline = false;
    const base = '/v1/communities/$c/rides/${live.r}';
    final client = ApiClient(baseUrl: 'https://api.test', tokenProvider: () => 'token', client: MockClient((request) async {
      if (offline) throw http.ClientException('offline');
      return switch ((request.method, request.url.path)) {
        ('POST', '/v1/accounts/bootstrap') => json({'accountId': account}),
        ('GET', base) => json(live.rideJson()),
        ('GET', '$base/route') => json({...routeAnswer(id: live.r)}),
        ('GET', '$base/emergencies/active') => live.noSos(),
        _ => json({'statusCode': 404}, 404),
      };
    }));
    final auth = AuthController(api: client)..account = Account(accountId: account, username: 'rafi', displayName: 'Rafi');
    final cache = RouteCache(MemoryRouteRows());
    Future<void> openLive() async {
      await tester.pumpWidget(AuthScope(auth: auth, child: MaterialApp(theme: buildTheme(),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
        home: LiveRideScreen(key: UniqueKey(), community: community, rideId: live.r, positionSource: live.FakeSource(),
          sosStore: MemorySosStore(), routeCache: cache))));
      await tester.pumpAndSettle();
    }
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await openLive();
    expect(await cache.read(account, c, live.r), isNotNull);
    offline = true;
    await openLive();
    expect(find.textContaining('Offline: this is the ride and route saved on this phone'), findsOneWidget);
    expect(find.textContaining('Lakeview Point'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  test('map tiles are kept on the phone for 30 days', () {
    expect(offlineTileAge, const Duration(days: 30));
    expect(offlineTileBytes, 300 * 1024 * 1024);
  });

  testWidgets('the map tile layer uses the kept-tile store', (tester) async {
    late TileLayer layer;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      layer = mapTileLayer(context, MapImagery.fromKey('abcdefghijklmnop1234')!, MapStyle.dark);
      return const SizedBox();
    })));
    final provider = layer.tileProvider as NetworkTileProvider;
    expect(identical(provider.cachingProvider, mapTileCache), isTrue);
  });
}
