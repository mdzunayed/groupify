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

  test('stop names are read when present and missing names read as none', () {
    final plan = RoutePlan.fromJson({
      'revision': 2,
      'destination': {'latitude': 24.3636, 'longitude': 91.7558, 'name': 'Lakeview Point'},
      'breakpoints': [{'latitude': 23.8103, 'longitude': 90.4125, 'name': null}, {'latitude': 23.9, 'longitude': 90.5}],
    });
    expect([for (final stop in plan.stops) stop.name], [null, null, 'Lakeview Point']);
    expect(plan.destination!.named(null).name, isNull);
    expect(plan.destination!.named('Lake').latitude, 24.3636);
  });

  test('stop names are tidied as the server keeps them, and long place names are cut at a whole character', () {
    expect(tidyStopName('  Riverside\tCafe\n '), 'Riverside Cafe');
    expect(tidyStopName('\u00a0\u3000 '), isNull);
    expect(tidyStopName(''), isNull);
    // NFC writes য় as য and a nukta, so it counts two code points on the server; it is written that way here too.
    expect(tidyStopName('\u09B8\u09BE\u09DF\u09C7\u09A6\u09BE\u09AC\u09BE\u09A6'), '\u09B8\u09BE\u09AF\u09BC\u09C7\u09A6\u09BE\u09AC\u09BE\u09A6');
    expect(placeStopName('Dhanmondi Lake'), 'Dhanmondi Lake');
    final long = placeStopName('${'Lake ' * 15}Road 32, Dhaka')!;
    expect(long.runes.length, stopNameMaxLength);
    expect(long, endsWith('Lake Road…'));
    // A Bangla conjunct is one character of three code points: it is kept whole or left out, never split.
    final conjuncts = placeStopName('\u0995\u09CD\u09B7' * 30)!;
    expect(conjuncts.runes.length, lessThanOrEqualTo(stopNameMaxLength));
    expect(conjuncts, '${'\u0995\u09CD\u09B7' * 26}…');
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
    draft.nameBreakpoint(0, 'Riverside Cafe');
    draft.nameDestination('Lakeview Point');
    draft.nameBreakpoint(5, 'Nowhere');
    expect([for (final stop in draft.stops) stop.name], ['Riverside Cafe', 'Lakeview Point']);
    expect(draft.breakpoints.single.latitude, 23.8103);
    // A name is part of the route, so renaming a stop is a change to save.
    expect(draft.sameAs(RoutePlan(revision: 3, destination: const RidePoint(24.3065, 91.7296), breakpoints: const [RidePoint(23.8103, 90.4125)])), isFalse);
    expect(draft.sameAs(RoutePlan(revision: 3, destination: const RidePoint(24.3065, 91.7296, name: 'Lakeview Point'),
      breakpoints: const [RidePoint(23.8103, 90.4125, name: 'Riverside Cafe')])), isTrue);
    draft.nameDestination(null);
    expect(draft.destination!.name, isNull);
    for (var i = 0; i < 30; i++) {
      draft.addBreakpoint(RidePoint(23 + i / 100, 90));
    }
    expect(draft.breakpoints.length, RouteDraft.maxBreakpoints);
    expect(draft.canAddBreakpoint, isFalse);
  });
}
