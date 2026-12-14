import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/data/stations.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/trip_history.dart';

import 'fixtures/sample_card.dart';

void main() {
  final r = sampleRecords();
  List<String> raws(List<CardTransaction> l) => l.map((t) => t.rawHex).toList();

  test('merges overlapping scans without duplicates', () {
    expect(raws(mergeRecords(r.sublist(3), r)), sampleRawRecords);
  });

  test('merging the same scan twice changes nothing', () {
    expect(mergeRecords(r, r).length, 10);
  });

  test('orders by counter when scans arrive out of order', () {
    expect(raws(mergeRecords(r.sublist(0, 5), r.sublist(5))), sampleRawRecords);
  });

  test('keeps scan order when a record has no counter', () {
    const a = CardTransaction(fromStation: 1, toStation: 2, balanceAfter: 5, rawHex: 'x1');
    const b = CardTransaction(fromStation: 1, toStation: 2, balanceAfter: 4, rawHex: 'x2');
    expect(raws(mergeRecords([a], [b])), ['x2', 'x1']);
  });

  test('works out fares and recharges', () {
    final h = buildHistory(r);
    expect(h.map((e) => e.change).toList(), [-27, -36, -27, 50, -27, -36, 100, -27, -18, null]);
    expect(h[0].balanceBefore, 37);
    expect(h[3].rechargeAmount, 50);
    expect(h[3].balanceBefore, 50);
  });

  test('leaves the change empty across missing records', () {
    final h = buildHistory([...r.sublist(0, 4), ...r.sublist(7)]);
    expect(h[3].change, isNull);
    expect(h[5].fare, 18);
  });

  test('borrows a fare from the same route', () {
    final last = buildHistory(r).last;
    expect(last.fare, 27);
    expect(last.fareIsBorrowed, isTrue);
    expect(last.balanceBefore, isNull);
  });

  test('single ticket fare', () {
    final h = buildHistory(r);
    expect(h[0].singleTicketFare, 30);
    expect(h[8].singleTicketFare, 20);
    expect(HistoryEntry(r[0], -25, null).singleTicketFare, isNull);
  });

  test('summary', () {
    final s = HistorySummary.of(buildHistory(r));
    expect([s.trips, s.fares, s.recharged, s.saved], [8, 225, 150, 25]);
    expect(s.from, DateTime(2026, 7, 15, 20));
    expect(s.to, DateTime(2026, 9, 27, 14));
    expect(s.topRoute, 'Uttara South – Kazipara');
    expect(s.topRouteTrips, 4);
  });

  test('summary of nothing', () {
    final s = HistorySummary.of(const []);
    expect([s.trips, s.fares, s.recharged, s.saved], [0, 0, 0, 0]);
    expect(s.from, isNull);
    expect(s.topRoute, isNull);
  });

  test('unknown station code does not break the history', () {
    // Review Focus 3: a station missing from the map (Kamalapur when it opens).
    final h = buildHistory([syntheticRecord(counter: 12, from: 10, to: 95), syntheticRecord(counter: 10, from: 10, to: 95)]);
    expect(h.length, 2);
    expect(stationsBetween(h[0].tx.fromStation, h[0].tx.toStation), isNull);
    expect(HistorySummary.of(h).topRoute, 'Station 95 – Motijheel');
  });
}
