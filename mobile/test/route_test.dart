import 'package:flutter_test/flutter_test.dart';
import 'package:groupify/api/models.dart';
import 'package:groupify/widgets/common.dart';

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
}
