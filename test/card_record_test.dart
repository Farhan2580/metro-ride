import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/data/stations.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/date_text.dart';

import 'fixtures/sample_card.dart';

void main() {
  final r = sampleRecords();

  test('decodes record times', () {
    expect(r[0].time, DateTime(2026, 9, 27, 14));
    expect(r[3].time, DateTime(2026, 8, 13, 14));
    expect(r[9].time, DateTime(2026, 7, 15, 20));
  });

  test('reads the event counter', () {
    expect(r[0].counter, 0x033D);
    expect(r[9].counter, 0x032D);
  });

  test('marks recharges', () {
    expect(r[3].isRecharge, isTrue);
    expect(r[6].isRecharge, isTrue);
    expect(r[0].isRecharge, isFalse);
  });

  test('no time for a bad record', () {
    expect(const CardTransaction(fromStation: 1, toStation: 2, balanceAfter: 0, rawHex: 'demo').time, isNull);
    // month 0: bytes 4-6 all zero
    expect(
      const CardTransaction(
              fromStation: 60, toStation: 80, balanceAfter: 0, rawHex: '08 52 10 00 00 00 00 01 3C 01 50 0D 00 00 03 31')
          .time,
      isNull,
    );
  });

  test('names stations', () {
    expect(stationName(40), 'Farmgate');
    expect(stationName(65), 'Mirpur 10');
    expect(stationName(95), 'Station 95');
  });

  test('counts stations between', () {
    expect(stationsBetween(40, 65), 5);
    expect(stationsBetween(65, 40), 5);
    expect(stationsBetween(35, 65), 6);
    expect(stationsBetween(55, 35), 4);
    expect(stationsBetween(10, 90), 15);
    expect(stationsBetween(40, 95), isNull);
  });

  test('date text', () {
    final now = DateTime(2026, 12, 6, 15);
    expect(hourLabel(DateTime(2026, 9, 27, 14)), '2 PM');
    expect(hourLabel(DateTime(2026, 9, 27, 0)), '12 AM');
    expect(hourLabel(DateTime(2026, 9, 27, 12)), '12 PM');
    expect(shortDate(DateTime(2026, 9, 27), now: now), '27 Sep');
    expect(shortDate(DateTime(2026, 9, 27), now: DateTime(2027, 1, 2)), '27 Sep 2026');
    expect(shortDate(DateTime(2026, 9, 27), now: now, alwaysYear: true), '27 Sep 2026');
    expect(longDate(DateTime(2026, 9, 27)), 'Sunday, 27 September 2026');
    expect(dayLabel(DateTime(2026, 12, 6, 9), now: now), 'Today');
    expect(dayLabel(DateTime(2026, 12, 5, 22), now: now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 9, 27, 14), now: now), 'Sun, 27 Sep');
    expect(dayLabel(null, now: now), 'Date not on card');
    expect(groupedCardId('012E5510F3CD432A'), '012E 5510 F3CD 432A');
  });
}
