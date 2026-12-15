import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/widgets/common.dart';
import 'package:groupify/widgets/route_editor.dart';

void main() {
  test('route stops are breakpoints in order, then the destination', () {
    final plan = RoutePlan.fromJson({
      'revision': 1,
      'destination': {'latitude': 24.3636, 'longitude': 91.7558},
      'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125}],
    });
    expect(plan.stops.length, 2);
    expect(plan.stops.last.latitude, 24.3636);
    expect(RoutePlan.fromJson({'revision': 0, 'destination': null, 'breakpoints': []}).isEmpty, isTrue);
  });

  test('straight-line distance between Dhaka and Sreemangal is about 144 km', () {
    final d = directKm(23.8103, 90.4125, 24.3065, 91.7296);
    expect(d, closeTo(144, 5));
    expect(km(3.456), '3.5 km');
    expect(km(143.6), '144 km');
  });

  test('coordinates are read from plain pairs and maps links, and out-of-range values are refused', () {
    for (final input in ['23.8103, 90.4125', '23.8103 90.4125', ' 23.8103,90.4125 ', 'https://maps.example.com/@23.8103,90.4125,12z']) {
      final point = parseCoordinates(input);
      expect(point?.latitude, 23.8103, reason: input);
      expect(point?.longitude, 90.4125, reason: input);
    }
    expect(parseCoordinates('-33.86882, 151.209295')?.longitude, 151.209295);
    for (final input in ['', 'Dhaka', '91, 90', '23.8, 181', '23.8']) {
      expect(parseCoordinates(input), isNull, reason: input);
    }
  });

  test('a route draft keeps breakpoint order, moves and removes stops, and caps breakpoints', () {
    final draft = RouteDraft();
    expect(draft.isEmpty, isTrue);
    draft.setDestination(const RidePoint(24.3065, 91.7296));
    draft.addBreakpoint(const RidePoint(23.8103, 90.4125));
    draft.addBreakpoint(const RidePoint(24.0, 91.0));
    expect(draft.stops.map((p) => p.latitude), [23.8103, 24.0, 24.3065]);
    draft.moveBreakpoint(1, 0);
    expect(draft.breakpoints.first.latitude, 24.0);
    draft.removeBreakpoint(0);
    expect(draft.breakpoints.single.latitude, 23.8103);
    expect(draft.directKmTotal, closeTo(144, 5));
    expect(draft.sameAs(RoutePlan(revision: 3, destination: const RidePoint(24.3065, 91.7296), breakpoints: const [RidePoint(23.8103, 90.4125)])), isTrue);
    expect(draft.sameAs(RoutePlan(revision: 3, destination: null, breakpoints: const [RidePoint(23.8103, 90.4125)])), isFalse);
    for (var i = 0; i < 30; i++) {
      draft.addBreakpoint(RidePoint(23 + i / 100, 90));
    }
    expect(draft.breakpoints.length, RouteDraft.maxBreakpoints);
    expect(draft.canAddBreakpoint, isFalse);
  });
}
