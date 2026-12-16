import 'dart:async';
import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/map_imagery.dart';
import 'package:groupify/widgets/place_search.dart';
import 'package:groupify/widgets/route_editor.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const key = '0123456789abcdef0123456789abcdef';

http.Response places(List<Map<String, Object?>> properties, [int status = 200]) => http.Response(
  jsonEncode({'type': 'FeatureCollection', 'features': [for (final p in properties) {'type': 'Feature', 'properties': p}]}),
  status, headers: {'content-type': 'application/json'});

const lake = {'name': 'Dhanmondi Lake', 'address_line1': 'Dhanmondi Lake', 'address_line2': 'Road 32, Dhaka 1209, Bangladesh',
  'lat': 23.7465123, 'lon': 90.3760456};
const gulshan = {'name': 'Gulshan Lake Park', 'address_line2': 'Gulshan, Dhaka, Bangladesh', 'lat': 23.7925, 'lon': 90.4156};

Future<void> openPlanner(WidgetTester tester, RouteDraft draft, PlaceSearch search) async {
  await tester.binding.setSurfaceSize(const Size(400, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(
    child: RoutePlanner(draft: draft, search: search)))));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pump(PlaceSearchField.pause);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => debugMapImagery = null);

  test('a search asks Geoapify for five places in Bangladesh, nearest the given point first', () {
    final uri = PlaceSearch(key).uri('Dhanmondi lake', near: const RidePoint(23.8103, 90.4125));
    expect(uri.origin, 'https://api.geoapify.com');
    expect(uri.path, '/v1/geocode/autocomplete');
    expect(uri.queryParameters, {'text': 'Dhanmondi lake', 'filter': 'countrycode:bd', 'bias': 'proximity:90.4125,23.8103',
      'lang': 'en', 'limit': '5', 'apiKey': key});
    expect(PlaceSearch(key).uri('Banani').queryParameters.containsKey('bias'), isFalse);
  });

  test('results read the name and the rest of the address, skip places without a position, and failures say so', () async {
    final found = await PlaceSearch(key, client: MockClient((_) async => places([
      lake,
      {'address_line1': 'Road 27', 'address_line2': 'Road 27', 'lat': 23.756, 'lon': 90.374},
      {'name': 'Somewhere without a position'},
      {'name': '  ', 'formatted': 'Banani, Dhaka', 'lat': 23.79, 'lon': 90.40},
    ]))).search('Dhanmondi');
    expect([for (final p in found) p.name], ['Dhanmondi Lake', 'Road 27', 'Banani, Dhaka']);
    expect(found.first.detail, 'Road 32, Dhaka 1209, Bangladesh');
    expect(found.first.point.latitude, 23.7465123);
    expect(found[1].detail, isNull);

    for (final client in [
      MockClient((_) async => places(const [], 401)),
      MockClient((_) async => http.Response('not json', 200)),
      MockClient((_) async => throw http.ClientException('offline')),
    ]) {
      await expectLater(PlaceSearch(key, client: client).search('Dhanmondi'), throwsA(isA<PlaceSearchException>()));
    }
  });

  testWidgets('places show once typing pauses; picking one sets the stop and moves the map to it', (tester) async {
    debugMapImagery = MapImagery.fromKey(key);
    final asked = <Uri>[];
    final draft = RouteDraft();
    await openPlanner(tester, draft, PlaceSearch(key, client: MockClient((request) async {
      asked.add(request.url);
      return places([lake, gulshan]);
    })));
    expect(find.text('Search or tap the map to add'), findsOneWidget);

    await type(tester, 'Dh');
    expect(asked, isEmpty);
    await tester.enterText(find.byType(TextField).first, 'Dhanmondi');
    await tester.pump(PlaceSearchField.pause - const Duration(milliseconds: 1));
    expect(asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(asked, hasLength(1));
    expect(asked.single.queryParameters['text'], 'Dhanmondi');
    // Ranked from the middle of the map, which opens on Dhaka.
    expect(asked.single.queryParameters['bias'], 'proximity:90.4125,23.8103');
    expect(find.text('Road 32, Dhaka 1209, Bangladesh'), findsOneWidget);
    expect(find.text('Powered by Geoapify · © OpenStreetMap contributors'), findsOneWidget);

    await tester.tap(find.text('Dhanmondi Lake'));
    await tester.pumpAndSettle();
    expect(draft.destination?.latitude, 23.746512);
    expect(draft.destination?.longitude, 90.376046);
    // The place's name becomes the stop's name.
    expect(draft.destination?.name, 'Dhanmondi Lake');
    expect(find.text('Destination · 23.7465, 90.3760'), findsOneWidget);
    expect(find.text('Road 32, Dhaka 1209, Bangladesh'), findsNothing);
    final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
    expect(camera.center.latitude, closeTo(23.746512, 1e-6));
    expect(camera.zoom, 14);
    // After the destination, the next pick adds a breakpoint, and the map fits both.
    expect(find.widgetWithText(TextField, 'Search a breakpoint'), findsOneWidget);

    await type(tester, 'Gulshan');
    await tester.tap(find.text('Gulshan Lake Park'));
    await tester.pumpAndSettle();
    expect(draft.breakpoints.single.latitude, 23.7925);
    expect(draft.breakpoints.single.name, 'Gulshan Lake Park');
    expect(MapCamera.of(tester.element(find.byType(MarkerLayer))).zoom, lessThan(14));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('only the latest search shows its places', (tester) async {
    final first = Completer<http.Response>();
    final draft = RouteDraft();
    await openPlanner(tester, draft, PlaceSearch(key, client: MockClient((request) =>
      request.url.queryParameters['text'] == 'Dhanmondi' ? first.future : Future.value(places([gulshan])))));

    await tester.enterText(find.byType(TextField).first, 'Dhanmondi');
    await tester.pump(PlaceSearchField.pause);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await type(tester, 'Gulshan');
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Gulshan Lake Park'), findsOneWidget);
    first.complete(places([lake]));
    await tester.pumpAndSettle();
    expect(find.text('Dhanmondi Lake'), findsNothing);
    expect(find.text('Gulshan Lake Park'), findsOneWidget);
  });

  testWidgets('no match and a failed search each say so, and a failed search can be tried again', (tester) async {
    var calls = 0;
    await openPlanner(tester, RouteDraft(), PlaceSearch(key, client: MockClient((request) async {
      calls++;
      if (request.url.queryParameters['text'] == 'Nowhere') return places(const []);
      return calls == 2 ? places(const [], 503) : places([lake]);
    })));

    await type(tester, 'Nowhere');
    expect(find.text('No places in Bangladesh match “Nowhere”.'), findsOneWidget);

    await type(tester, 'Dhanmondi');
    expect(find.textContaining('Search is not available right now.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Dhanmondi Lake'), findsOneWidget);
    expect(calls, 3);
  });

  testWidgets('a build without a map key offers no search', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(
      child: RoutePlanner(draft: RouteDraft())))));
    expect(find.byType(PlaceSearchField), findsNothing);
    expect(find.text('Add by coordinates'), findsOneWidget);
  });
}
