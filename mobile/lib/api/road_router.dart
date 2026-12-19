import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

/// The road could not be found: Geoapify could not be reached, found no road between the stops, or did not answer as
/// documented.
class RoadRouteException implements Exception {
  const RoadRouteException();
}

/// Road routing with Geoapify's Routing API (ADR-070). It uses the app's map key, so it is only offered when the build
/// has one. Each request asks for the road between two stops and costs one credit of the free plan's daily 3,000.
class RoadRouter {
  RoadRouter(this.key, {http.Client? client}) : _http = client ?? http.Client();

  final String key;
  final http.Client _http;

  void close() => _http.close();

  /// The request for the road from [from] to [to]. Waypoints go latitude first, as Geoapify's routing expects.
  Uri uri(RidePoint from, RidePoint to, RoadMode mode) => Uri.https('api.geoapify.com', '/v1/routing', {
    'waypoints': '${from.latitude},${from.longitude}|${to.latitude},${to.longitude}',
    'mode': mode.name,
    'apiKey': key,
  });

  /// The request for directions from [from] to [to]: the same road, with each step's instruction (OD-05, ADR-086).
  Uri directionsUri(RidePoint from, RidePoint to, RoadMode mode) => Uri.https('api.geoapify.com', '/v1/routing', {
    'waypoints': '${from.latitude},${from.longitude}|${to.latitude},${to.longitude}',
    'mode': mode.name,
    'details': 'instruction_details',
    'apiKey': key,
  });

  /// Directions from [from] to [to] for [mode]: the road's length and Geoapify's travel time, and its steps in order,
  /// each with its length, time and instruction. Throws [RoadRouteException] when they cannot be found. One credit,
  /// as a road leg is.
  Future<LegDirections> directions(RidePoint from, RidePoint to, RoadMode mode) async {
    if (from.latitude == to.latitude && from.longitude == to.longitude) {
      return const LegDirections(distanceMeters: 0, seconds: 0, steps: []);
    }
    final http.Response response;
    try {
      response = await _http.get(directionsUri(from, to, mode)).timeout(const Duration(seconds: 15));
    } on Exception {
      throw const RoadRouteException();
    }
    if (response.statusCode != 200) throw const RoadRouteException();
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final properties = ((body['features'] as List).first as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
      double number(Object? value, double max) {
        final n = (value as num).toDouble();
        if (!n.isFinite || n < 0 || n > max) throw const FormatException('Out of range');
        return n;
      }
      const maxMeters = 20000000.0, maxSeconds = 30 * 24 * 3600.0;
      final leg = (properties['legs'] as List).first as Map<String, dynamic>;
      final steps = [
        for (final step in (leg['steps'] as List? ?? const []).cast<Map<String, dynamic>>())
          DirectionStep(
            distanceMeters: number(step['distance'], maxMeters),
            seconds: number(step['time'], maxSeconds),
            text: switch ((step['instruction'] as Map?)?['text']) {
              final String text when text.trim().isNotEmpty => text.trim(),
              _ => throw const FormatException('Step without an instruction'),
            },
            type: (step['instruction'] as Map?)?['type'] as String?,
          ),
      ];
      return LegDirections(distanceMeters: number(properties['distance'], maxMeters),
        seconds: number(properties['time'], maxSeconds), steps: steps);
    } on Object {
      throw const RoadRouteException();
    }
  }

  /// The road from [from] to [to] for [mode]: its length and its line. Throws [RoadRouteException] when it cannot be
  /// found.
  Future<RoadLeg> leg(RidePoint from, RidePoint to, RoadMode mode) async {
    // Two stops in the same place need no road, and no request.
    if (from.latitude == to.latitude && from.longitude == to.longitude) return RoadLeg(distanceMeters: 0, points: [from, to]);
    final http.Response response;
    try {
      response = await _http.get(uri(from, to, mode)).timeout(const Duration(seconds: 15));
    } on Exception {
      throw const RoadRouteException();
    }
    if (response.statusCode != 200) throw const RoadRouteException();
    try {
      // GeoJSON: one feature whose geometry is a MultiLineString with a line of [longitude, latitude] positions for each
      // leg, and whose distance is in metres.
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final feature = (body['features'] as List).first as Map<String, dynamic>;
      final distance = ((feature['properties'] as Map<String, dynamic>)['distance'] as num).toDouble();
      final geometry = feature['geometry'] as Map<String, dynamic>;
      final lines = switch (geometry['type']) {
        'MultiLineString' => geometry['coordinates'] as List,
        'LineString' => [geometry['coordinates']],
        _ => throw const FormatException('Unknown geometry'),
      };
      final points = <RidePoint>[];
      for (final line in lines) {
        for (final position in line as List) {
          final longitude = ((position as List)[0] as num).toDouble(), latitude = (position[1] as num).toDouble();
          if (!latitude.isFinite || !longitude.isFinite || latitude.abs() > 90 || longitude.abs() > 180) {
            throw const FormatException('Position outside WGS84');
          }
          if (points.isEmpty || points.last.latitude != latitude || points.last.longitude != longitude) {
            points.add(RidePoint(latitude, longitude));
          }
        }
      }
      if (!distance.isFinite || distance < 0 || distance > 20000000) throw const FormatException('Distance out of range');
      // A road shorter than one point still joins the two stops.
      return RoadLeg(distanceMeters: distance.round(), points: points.length >= 2 ? points : [from, to]);
    } on Object {
      throw const RoadRouteException();
    }
  }
}
