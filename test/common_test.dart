import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/widgets/common.dart';

void main() {
  test('how long the balance lasts, in riding days', () {
    expect(formatDaysLeft(null), 'Scan after a few trips to see how long your balance lasts');
    expect(formatDaysLeft(0.27), 'Not enough for a full day of riding');
    expect(formatDaysLeft(1.4), 'Enough for about 1 more day of riding');
    expect(formatDaysLeft(5.9), 'Enough for about 5 more days of riding');
  });
}
