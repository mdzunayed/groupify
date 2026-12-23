import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../live/location_sharing.dart';
import '../theme.dart';
import 'map_imagery.dart';

/// Colours of the dark live map.
class LiveMapColors {
  static const background = AppColors.night;
  static const control = AppColors.nightRaised;
  static const controlBorder = AppColors.nightBorder;
  static const grid = AppColors.nightGrid;
  static const route = AppColors.nightRoute;
  static const stale = AppColors.nightMuted;
}

LatLng latLng(RidePoint p) => LatLng(p.latitude, p.longitude);

/// The live ride map on Geoapify's dark style: the planned route along its saved road (or as dotted straight legs when it
/// was saved without one), the rider's own shared trail as a solid line, other riders who share their location, other
/// riders' SOS at their last-known points, and this phone's latest reading. A build without a map key draws a coordinate grid and a scale bar on a dark background instead of
/// streets.
class LiveMap extends StatelessWidget {
  const LiveMap({super.key, required this.controller, required this.route, required this.me, required this.trails,
    required this.riders, required this.isLive, required this.vehicle, required this.onRiderTap, required this.onGesture,
    required this.onReady, required this.padding, required this.summary, this.sos = const [], this.onSosTap,
    this.creditsPadding = EdgeInsets.zero, this.describe, this.sosName});

  final MapController controller;
  final RoutePlan? route;
  final Fix? me;
  final List<List<RidePoint>> trails;
  final List<RiderLocation> riders;
  final bool Function(RiderLocation) isLive;
  final RiderType? vehicle;
  final ValueChanged<RiderLocation> onRiderTap;

  /// A rider's initials (null when they have no saved name) and the words under their marker ("Live", "Last seen 6 min
  /// ago"), so live and last-seen positions differ in words as well as colour and size.
  final ({String? initials, String label}) Function(RiderLocation rider)? describe;

  /// The name on another rider's SOS marker ("SOS · Sana K.").
  final String Function(EmergencyRecord record)? sosName;

  /// Active SOS records with a last-known point.
  final List<EmergencyRecord> sos;
  final ValueChanged<EmergencyRecord>? onSosTap;
  final VoidCallback onGesture;
  final VoidCallback onReady;

  /// Space the overlays cover, kept clear when the map fits its content.
  final EdgeInsets padding;

  /// What the map shows, for screen readers (the map itself is not navigable without sight).
  final String summary;

  /// Keeps the map credits, in the bottom left corner, clear of the buttons drawn over the map.
  final EdgeInsets creditsPadding;

  // Dhaka, the launch market, when there is nothing to centre on.
  static const fallbackCenter = LatLng(23.8103, 90.4125);

  /// Everything worth fitting on screen.
  static List<LatLng> content(RoutePlan? route, Fix? me, List<RiderLocation> riders, [List<EmergencyRecord> sos = const []]) => [
    ...?route?.stops.map(latLng),
    for (final leg in route?.road?.legs ?? const <RoadLeg>[]) ...leg.points.map(latLng),
    if (me != null) LatLng(me.latitude, me.longitude),
    for (final rider in riders) latLng(rider.point),
    for (final record in sos) if (record.location != null) latLng(record.location!.point),
  ];

  static CameraFit? fitFor(List<LatLng> points, EdgeInsets padding) {
    if (points.isEmpty) return null;
    if (points.length == 1) {
      // Pad a single point into a small box, so it gets a sensible zoom instead of the maximum.
      final p = points.single;
      return CameraFit.bounds(bounds: LatLngBounds(LatLng(p.latitude - 0.01, p.longitude - 0.01),
        LatLng(p.latitude + 0.01, p.longitude + 0.01)), padding: padding, maxZoom: 16);
    }
    return CameraFit.coordinates(coordinates: points, padding: padding, maxZoom: 16);
  }

  @override
  Widget build(BuildContext context) {
    final stops = route?.stops ?? const <RidePoint>[];
    final breakpoints = route?.breakpoints ?? const <RidePoint>[];
    final destination = route?.destination;
    final road = route?.road;
    final fit = fitFor(content(route, me, riders, sos), padding);
    final alerts = [for (final record in sos) if (record.location != null) record];
    final here = me;
    final imagery = mapImagery;
    return Semantics(label: imagery == null ? summary : '$summary ${MapImagery.credit}', child: ExcludeSemantics(child: FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: fallbackCenter,
        initialZoom: 7,
        initialCameraFit: fit,
        minZoom: 3,
        maxZoom: 18,
        backgroundColor: LiveMapColors.background,
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onPositionChanged: (_, hasGesture) { if (hasGesture) onGesture(); },
        onMapReady: onReady,
      ),
      children: [
        if (imagery != null) mapTileLayer(context, imagery, MapStyle.dark) else const _Graticule(),
        if (stops.length > 1) PolylineLayer(polylines: [
          if (road != null)
            for (final leg in road.legs) Polyline(points: leg.points.map(latLng).toList(), color: LiveMapColors.route.withValues(alpha: 0.6),
              strokeWidth: 5, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round)
          else
            Polyline(points: stops.map(latLng).toList(), color: LiveMapColors.route.withValues(alpha: 0.9), strokeWidth: 4,
              pattern: StrokePattern.dotted(spacingFactor: 2)),
        ]),
        if (trails.any((t) => t.length > 1)) PolylineLayer(polylines: [
          for (final trail in trails) if (trail.length > 1)
            Polyline(points: trail.map(latLng).toList(), color: LiveMapColors.route, strokeWidth: 7,
              borderColor: AppColors.routeHalo, borderStrokeWidth: 4, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
        ]),
        if (here != null || alerts.isNotEmpty) CircleLayer(circles: [
          for (final record in alerts) CircleMarker(point: latLng(record.location!.point), radius: record.location!.accuracyM,
            useRadiusInMeter: true, color: AppColors.sosFill, borderColor: AppColors.sosEdge, borderStrokeWidth: 1),
          if (here != null) CircleMarker(point: LatLng(here.latitude, here.longitude), radius: here.accuracyM, useRadiusInMeter: true,
            color: AppColors.brand.withValues(alpha: 0.14), borderColor: AppColors.brand.withValues(alpha: 0.4), borderStrokeWidth: 1),
        ]),
        MarkerLayer(markers: [
          for (var i = 0; i < breakpoints.length; i++) Marker(point: latLng(breakpoints[i]), width: 30, height: 30,
            child: _Dot(child: Text('${i + 1}', style: TextStyle(fontFamily: AppText.barlow,
              fontSize: 15, fontWeight: FontWeight.w700, color: context.colors.text)))),
          if (destination != null) Marker(point: latLng(destination), width: 48, height: 48, alignment: Alignment.topCenter,
            child: const _FlagPin()),
          // The disc sits on the rider's point and the label hangs under it.
          for (final rider in riders) Marker(point: latLng(rider.point), width: 132, height: _RiderMarker.height,
            alignment: Alignment(0, 1 - _RiderMarker.disc / _RiderMarker.height),
            child: _RiderMarker(live: isLive(rider), vehicle: vehicle, onTap: () => onRiderTap(rider),
              about: describe?.call(rider) ?? (initials: null, label: isLive(rider) ? 'Live' : 'Last seen'))),
          if (here != null) Marker(point: LatLng(here.latitude, here.longitude), width: 64, height: 64, child: const _MeMarker()),
          for (final record in alerts) Marker(point: latLng(record.location!.point), width: 150, height: _SosMarker.height,
            alignment: Alignment(0, 1 - _SosMarker.halo / _SosMarker.height),
            child: _SosMarker(label: 'SOS · ${sosName?.call(record) ?? 'Rider'}',
              onTap: onSosTap == null ? null : () => onSosTap!(record))),
        ]),
        // Bottom left, just above the riders button (the map runs 28 px under the sheet).
        if (imagery == null) const Scalebar(alignment: Alignment.bottomLeft, padding: EdgeInsets.fromLTRB(20, 20, 20, 130),
          textStyle: TextStyle(fontFamily: 'Montserrat', color: AppColors.nightMuted, fontSize: 12, fontWeight: FontWeight.w600),
          lineColor: AppColors.nightMuted, strokeWidth: 2, length: ScalebarLength.s),
        // The saved road also comes from Geoapify and OpenStreetMap, so it keeps the credits even without map imagery.
        if (imagery != null || road != null) MapCredits(dark: true, alignment: Alignment.bottomLeft, padding: creditsPadding),
      ],
    )));
  }
}

/// A numbered stop, as on the route editor: white with a route-blue ring.
class _Dot extends StatelessWidget {
  const _Dot({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(alignment: Alignment.center,
    decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: LiveMapColors.route, width: 2.5),
      boxShadow: const [BoxShadow(color: AppColors.shadowStrong, blurRadius: 6, offset: Offset(0, 2))]),
    child: child);
}

/// The destination: a white pin with a flag (design page 28).
class _FlagPin extends StatelessWidget {
  const _FlagPin();

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.topCenter, children: [
    Icon(Icons.location_on, size: 48, color: Colors.white, shadows: [Shadow(color: AppColors.shadowStrong, blurRadius: 8, offset: Offset(0, 2))]),
    Padding(padding: EdgeInsets.only(top: 9), child: Icon(Icons.flag, size: 18, color: context.colors.text)),
  ]);
}

/// The words under a marker, on a dark pill so they read over any map.
class _MarkerLabel extends StatelessWidget {
  const _MarkerLabel({required this.text, this.color = AppColors.nightGlass});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(height: 22, child: FittedBox(fit: BoxFit.scaleDown, child: Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
    child: Text(text, maxLines: 1, style: const TextStyle(fontFamily: AppText.sans, fontSize: 12, height: 1.25,
      fontWeight: FontWeight.w700, color: Colors.white)))));
}

/// Another rider who shares their location: a white disc with their initials and "Live" while their point is fresh; a
/// smaller grey disc with "Last seen …" once it is not.
class _RiderMarker extends StatelessWidget {
  const _RiderMarker({required this.live, required this.vehicle, required this.about, required this.onTap});
  final bool live;
  final RiderType? vehicle;
  final ({String? initials, String label}) about;
  final VoidCallback onTap;

  static const disc = 44.0, height = disc + 4 + 22;

  @override
  Widget build(BuildContext context) {
    final size = live ? 40.0 : 34.0;
    final initials = about.initials;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(width: disc, height: disc, child: Center(child: GestureDetector(onTap: onTap, child: Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: BoxDecoration(color: live ? Colors.white : LiveMapColors.stale, shape: BoxShape.circle,
          border: Border.all(color: LiveMapColors.background, width: 2),
          boxShadow: const [BoxShadow(color: AppColors.shadowStrong, blurRadius: 8, offset: Offset(0, 2))]),
        child: initials == null
            ? Icon(vehicle == RiderType.bicycle ? Icons.pedal_bike : Icons.two_wheeler, size: size * 0.5, color: context.colors.text)
            : Text(initials, style: TextStyle(fontFamily: AppText.barlow, fontSize: live ? 16 : 14, fontWeight: FontWeight.w700,
                color: context.colors.text)))))),
      const SizedBox(height: 4),
      _MarkerLabel(text: about.label),
    ]);
  }
}

/// Another rider's SOS at the last point they shared before sending it: red, larger than any rider, with a warning sign
/// and "SOS · name" under it.
class _SosMarker extends StatelessWidget {
  const _SosMarker({required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;

  static const halo = 56.0, height = halo + 2 + 22;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
    GestureDetector(onTap: onTap, child: Container(width: halo, height: halo, alignment: Alignment.center,
      decoration: const BoxDecoration(color: AppColors.sosHalo, shape: BoxShape.circle),
      child: Container(width: 42, height: 42, alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.sos, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: AppColors.shadowStrong, blurRadius: 8, offset: Offset(0, 2))]),
        child: const Icon(Icons.warning_amber_rounded, size: 22, color: Colors.white)))),
    const SizedBox(height: 2),
    _MarkerLabel(text: label, color: AppColors.sos),
  ]);
}

class _MeMarker extends StatelessWidget {
  const _MeMarker();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: AppColors.brand.withValues(alpha: 0.28), shape: BoxShape.circle),
    alignment: Alignment.center,
    child: Container(width: 38, height: 38,
      decoration: BoxDecoration(color: AppColors.brand, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(color: AppColors.shadowStrong, blurRadius: 8, offset: Offset(0, 2))]),
      child: const Icon(Icons.navigation, size: 18, color: Colors.white)),
  );
}

/// Faint latitude and longitude lines, so panning and zooming read as movement on a map with no imagery.
class _Graticule extends StatelessWidget {
  const _Graticule();

  static const _steps = [0.0005, 0.001, 0.002, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0];

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final pixelsPerDegree = 256 * math.pow(2, camera.zoom) / 360;
    final step = _steps.firstWhere((s) => s * pixelsPerDegree >= 110, orElse: () => _steps.last);
    final bounds = camera.visibleBounds;
    final south = math.max(-85.0, bounds.south - step), north = math.min(85.0, bounds.north + step);
    final west = math.max(-180.0, bounds.west - step), east = math.min(180.0, bounds.east + step);
    final lines = <Polyline>[];
    for (var lat = (south / step).floor() * step; lat <= north && lines.length < 80; lat += step) {
      lines.add(Polyline(points: [LatLng(lat, west), LatLng(lat, east)], color: LiveMapColors.grid, strokeWidth: 1));
    }
    for (var lng = math.max(-180.0, (west / step).floor() * step); lng <= east && lines.length < 160; lng += step) {
      lines.add(Polyline(points: [LatLng(south, lng), LatLng(north, lng)], color: LiveMapColors.grid, strokeWidth: 1));
    }
    return PolylineLayer(polylines: lines, simplificationTolerance: 0);
  }
}
