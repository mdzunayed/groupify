import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../theme.dart';

/// The two map looks in the design: a light map for route planning and a dark one for the live ride.
enum MapStyle {
  light('osm-bright'),
  dark('dark-matter');

  const MapStyle(this.id);

  /// Geoapify's name for the style.
  final String id;
}

/// Raster map tiles from Geoapify's free plan, built on OpenStreetMap data (ADR-067).
class MapImagery {
  const MapImagery._(this.key);

  /// Imagery for [key], or null when it is not a usable key. A Geoapify key is letters and digits, so anything else is
  /// refused rather than let it change the tile address.
  static MapImagery? fromKey(String key) {
    final trimmed = key.trim();
    return RegExp(r'^[A-Za-z0-9]{16,64}$').hasMatch(trimmed) ? MapImagery._(trimmed) : null;
  }

  final String key;

  /// The XYZ tile template for [style]. On high-density screens flutter_map fills `{r}` with `@2x`, which Geoapify serves
  /// as one 512 px tile of the same area, so the map stays sharp without asking for more tiles.
  String urlTemplate(MapStyle style) => 'https://maps.geoapify.com/v1/tile/${style.id}/{z}/{x}/{y}{r}.png?apiKey=$key';

  /// Credits the imagery needs, read out with the map's description.
  static const credit = 'Map imagery by Geoapify. Map data © OpenMapTiles, © OpenStreetMap contributors.';
}

/// Imagery a test puts in place of the build's own.
@visibleForTesting
MapImagery? debugMapImagery;

/// This build's map imagery, or null when the build has no Geoapify key: the maps then draw a plain coordinate canvas
/// and make no tile request.
MapImagery? get mapImagery => debugMapImagery ?? MapImagery.fromKey(geoapifyKey);

/// How long the tiles this phone has already shown keep loading without asking Geoapify again, so a map opened without
/// signal still shows the places the rider looked at (ADR-081). Nothing is downloaded ahead of time.
const offlineTileAge = Duration(days: 30);

/// The most room the kept tiles may take on the phone.
const offlineTileBytes = 300 * 1024 * 1024;

/// flutter_map's own tile store, keeping tiles for [offlineTileAge] whatever the response's cache headers say. Without
/// this a tile past its headers' age is asked for again, and offline it would not show at all.
MapCachingProvider get mapTileCache =>
    BuiltInMapCachingProvider.getOrCreateInstance(overrideFreshAge: offlineTileAge, maxCacheSize: offlineTileBytes);

/// Geoapify tiles in [style], sharp on high-density screens, and kept on the phone for offline use.
TileLayer mapTileLayer(BuildContext context, MapImagery imagery, MapStyle style) => TileLayer(
  urlTemplate: imagery.urlTemplate(style),
  tileProvider: NetworkTileProvider(cachingProvider: mapTileCache),
  userAgentPackageName: 'com.groupify.groupify',
  retinaMode: RetinaMode.isHighDensity(context),
  maxNativeZoom: 20,
  tileUpdateTransformer: skipOutdatedSizeReports(),
);

/// Tile updates without the map's out-of-date size reports. flutter_map reports a new map size after the frame, with the
/// camera from that frame's layout. When the camera moved in between (a map that fits the route as soon as it is ready),
/// tiles loaded for the reported camera would replace the sharp tiles with blurry ones from the earlier zoom until the map
/// moved again. Such a report adds nothing, because the move after it was already reported with the new size. Taps are
/// left out, as in flutter_map's default.
@visibleForTesting
TileUpdateTransformer skipOutdatedSizeReports() {
  MapCamera? latest;
  return StreamTransformer.fromHandlers(handleData: (update, sink) {
    final camera = update.mapEvent.camera;
    final previous = latest;
    if (update.mapEvent is MapEventNonRotatedSizeChange && previous != null &&
        (camera.zoom != previous.zoom || camera.center != previous.center)) {
      return;
    }
    latest = camera;
    if (!update.wasTriggeredByTap()) sink.add(update);
  });
}

/// The credits the imagery's terms ask for: "Powered by Geoapify" on the free plan, OpenMapTiles for the style and
/// OpenStreetMap for the data, each opening its page. As the OpenStreetMap attribution guidelines allow, they show for five
/// seconds when the map opens and then fold into an (i) button that shows them again; a gesture on the map folds them
/// early. They open above the button, so the button can sit just above other buttons on the map without the credits
/// covering them.
class MapCredits extends StatefulWidget {
  const MapCredits({super.key, required this.dark, this.alignment = Alignment.bottomRight, this.padding = EdgeInsets.zero});

  /// On the dark live map rather than the light planning map.
  final bool dark;

  /// A bottom corner of the map.
  final Alignment alignment;

  /// Space between the map's edges and the button's 44 px touch area.
  final EdgeInsets padding;

  static const geoapify = 'https://www.geoapify.com/';
  static const openMapTiles = 'https://openmaptiles.org/';
  static const openStreetMap = 'https://www.openstreetmap.org/copyright';

  @override
  State<MapCredits> createState() => _MapCreditsState();
}

class _MapCreditsState extends State<MapCredits> {
  late final _links = [
    for (final url in const [MapCredits.geoapify, MapCredits.openMapTiles, MapCredits.openStreetMap])
      TapGestureRecognizer()..onTap = () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
  ];
  Timer? _timer;
  StreamSubscription<MapEvent>? _mapEvents;
  var _open = true;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 5), _fold);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A gesture on the map folds the credits; the app's own camera moves, such as following the rider, do not.
    _mapEvents ??= MapController.of(context).mapEventStream.listen((event) {
      if (ExpandableAttributionLayer.defaultMinimizeOnMapEvent(event)) _fold();
    });
  }

  void _fold() {
    _timer?.cancel();
    if (mounted && _open) setState(() => _open = false);
  }

  void _toggle() {
    _timer?.cancel();
    setState(() => _open = !_open);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _mapEvents?.cancel();
    for (final link in _links) {
      link.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final background = widget.dark ? AppColors.nightGlass : context.colors.surface;
    final foreground = widget.dark ? AppColors.nightMuted : context.colors.text;
    final link = TextStyle(decoration: TextDecoration.underline, decorationColor: foreground);
    final label = _open ? 'Hide map credits' : 'Show map credits';
    return Align(alignment: widget.alignment, child: Padding(padding: widget.padding, child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: widget.alignment.x > 0 ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: !_open ? const SizedBox.shrink() : Container(
          // In line with the button's edge, and narrow enough to leave room for the buttons on the other side of the map.
          margin: const EdgeInsets.symmetric(horizontal: 8),
          constraints: const BoxConstraints(maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
          child: Text.rich(TextSpan(
            style: TextStyle(fontFamily: 'Montserrat', fontSize: 11, height: 1.35, color: foreground),
            children: [
              const TextSpan(text: 'Powered by '),
              TextSpan(text: 'Geoapify', style: link, recognizer: _links[0]),
              const TextSpan(text: ' | '),
              // A no-break space keeps each © with its name.
              TextSpan(text: '©\u00A0OpenMapTiles', style: link, recognizer: _links[1]),
              const TextSpan(text: ' '),
              TextSpan(text: '©\u00A0OpenStreetMap contributors', style: link, recognizer: _links[2]),
            ],
          )),
        )),
        Tooltip(message: label, child: Semantics(button: true, label: label, excludeSemantics: true, child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          // A 28 px button in a 44 px touch area.
          child: Padding(padding: const EdgeInsets.all(8), child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: background, shape: BoxShape.circle),
            child: Icon(_open ? Icons.close : Icons.info_outline, size: 18, color: foreground),
          )),
        ))),
      ],
    )));
  }
}
