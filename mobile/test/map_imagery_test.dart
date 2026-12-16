import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/theme.dart';
import 'package:groupify/widgets/live_map.dart';
import 'package:groupify/widgets/map_imagery.dart';
import 'package:groupify/widgets/route_editor.dart';
import 'package:material_ui/material_ui.dart';

const key = '0123456789abcdef0123456789abcdef';

Widget dense(Widget child, {Size size = const Size(400, 800)}) => MaterialApp(theme: buildTheme(), home: Builder(
  builder: (context) => MediaQuery(data: MediaQuery.of(context).copyWith(devicePixelRatio: 3, size: size),
    child: Scaffold(body: child))));

Widget liveMap() => LiveMap(controller: MapController(), route: null, me: null, trails: const [], riders: const [],
  isLive: (_) => true, vehicle: RiderType.motorcycle, onRiderTap: (_) {}, onGesture: () {}, onReady: () {},
  padding: EdgeInsets.zero, summary: 'Live ride map.');

Finder credits() => find.textContaining('Powered by', findRichText: true);

void main() {
  tearDown(() => debugMapImagery = null);

  test('a Geoapify key is letters and digits; anything else leaves the maps without imagery', () {
    expect(MapImagery.fromKey(key)?.key, key);
    expect(MapImagery.fromKey('  $key\n')?.key, key);
    for (final value in ['', 'abc123', '$key&style=x', '0123456789abcdef 0123456789abcdef', '0123456789abcdef/../x', 'ключ$key']) {
      expect(MapImagery.fromKey(value), isNull, reason: value);
    }
  });

  test('route planning uses the light style and the live ride the dark one, with high-density tiles where asked', () {
    final imagery = MapImagery.fromKey(key)!;
    expect(imagery.urlTemplate(MapStyle.light), 'https://maps.geoapify.com/v1/tile/osm-bright/{z}/{x}/{y}{r}.png?apiKey=$key');
    expect(imagery.urlTemplate(MapStyle.dark), 'https://maps.geoapify.com/v1/tile/dark-matter/{z}/{x}/{y}{r}.png?apiKey=$key');
  });

  test('a build without a key has no map imagery', () {
    expect(mapImagery, isNull);
  });

  test('a size report made before the camera moved does not load tiles for the camera it replaced', () async {
    MapCamera camera(double zoom) => MapCamera(crs: const Epsg3857(), center: const LatLng(23.81, 90.41), zoom: zoom,
      rotation: 0, nonRotatedSize: const Size(430, 653));
    final before = camera(7);
    final fitted = camera(11.4);
    final events = <MapEvent>[
      // The route is fitted as the map becomes ready, then flutter_map reports the size it laid out with the camera before.
      MapEventMove(source: MapEventSource.mapController, oldCamera: before, camera: fitted),
      MapEventNonRotatedSizeChange(source: MapEventSource.nonRotatedSizeChange, oldCamera: before, camera: before),
      // The sheet shrinks later: that report is current and loads the tiles that come into view.
      MapEventNonRotatedSizeChange(source: MapEventSource.nonRotatedSizeChange, oldCamera: fitted,
        camera: fitted.withNonRotatedSize(const Size(430, 780))),
      MapEventTap(tapPosition: const LatLng(23.8, 90.4), source: MapEventSource.tap, camera: fitted),
    ];
    final passed = await Stream.fromIterable(events.map((event) => TileUpdateEvent(mapEvent: event)))
        .transform(skipOutdatedSizeReports()).map((update) => update.mapEvent).toList();
    expect(passed, [events[0], events[2]]);
  });

  testWidgets('without a key the live map draws its coordinate grid and asks for no tiles', (tester) async {
    await tester.pumpWidget(dense(liveMap()));
    expect(find.byType(TileLayer), findsNothing);
    expect(find.byType(MapCredits), findsNothing);
    expect(find.byType(Scalebar), findsOneWidget);
  });

  testWidgets('the live map draws sharp dark tiles and credits that fold into a button after five seconds', (tester) async {
    debugMapImagery = MapImagery.fromKey(key);
    await tester.pumpWidget(dense(liveMap()));

    final layer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(layer.urlTemplate, 'https://maps.geoapify.com/v1/tile/dark-matter/{z}/{x}/{y}{r}.png?apiKey=$key');
    expect(layer.resolvedRetinaMode, RetinaMode.server);
    expect(find.byType(Scalebar), findsNothing);
    expect(tester.widget<MapCredits>(find.byType(MapCredits)).dark, isTrue);
    expect(tester.getSemantics(find.byType(LiveMap)).label, contains('Map data © OpenMapTiles, © OpenStreetMap contributors'));

    expect(credits(), findsOneWidget);
    expect(tester.widget<RichText>(credits()).text.toPlainText(), 'Powered by Geoapify | ©\u00A0OpenMapTiles ©\u00A0OpenStreetMap contributors');

    await tester.pump(const Duration(seconds: 4));
    expect(credits(), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(credits(), findsNothing);

    await tester.tap(find.byTooltip('Show map credits'));
    await tester.pumpAndSettle();
    expect(credits(), findsOneWidget);
    await tester.tap(find.byTooltip('Hide map credits'));
    await tester.pumpAndSettle();
    expect(credits(), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('route planning shows the light map with its credits, and a tap adds a stop and folds the credits', (tester) async {
    debugMapImagery = MapImagery.fromKey(key);
    final draft = RouteDraft();
    await tester.pumpWidget(dense(SingleChildScrollView(child: RoutePlanner(draft: draft)), size: const Size(400, 1200)));

    expect(find.text('Search or tap the map to add'), findsOneWidget);
    final layer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(layer.urlTemplate, 'https://maps.geoapify.com/v1/tile/osm-bright/{z}/{x}/{y}{r}.png?apiKey=$key');
    expect(layer.resolvedRetinaMode, RetinaMode.server);
    expect(tester.widget<MapCredits>(find.byType(MapCredits)).dark, isFalse);
    expect(credits(), findsOneWidget);

    // A single tap is told apart from a double tap (zoom) once the double-tap time has passed.
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(draft.destination, isNotNull);
    await tester.pumpAndSettle();
    expect(credits(), findsNothing);
    expect(find.byTooltip('Show map credits'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
