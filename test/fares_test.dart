import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/fares.dart';
import 'package:metro_sathi/services/trip_history.dart';

import 'fixtures/sample_card.dart';

void main() {
  final history = buildHistory(sampleRecords());

  test('estimate by stations ridden, Tk 20 to Tk 100', () {
    expect([for (final n in [1, 3, 4, 5, 6, 15]) estimatedFare(n)], [20, 20, 30, 30, 40, 100]);
  });

  test('a route from your own trips is exact, both ways', () {
    final q = quoteFare(75, 50, history)!;
    expect([q.single, q.withPass, q.fromYourTrips], [30, 27, true]);
    final back = quoteFare(50, 75, history)!;
    expect([back.single, back.fromYourTrips], [30, true]);
  });

  test('a route you have not ridden is an estimate', () {
    final q = quoteFare(90, 10, history)!;
    expect([q.single, q.withPass, q.fromYourTrips], [100, 90, false]);
  });

  test('no fare for the same station or an unknown one', () {
    expect(quoteFare(40, 40, history), isNull);
    expect(quoteFare(40, 95, history), isNull);
  });
}
