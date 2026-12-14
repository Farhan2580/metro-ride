import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/statement_pdf.dart';
import 'package:metro_sathi/services/trip_history.dart';

import 'fixtures/sample_card.dart';

void main() {
  final h = buildHistory(sampleRecords());

  test('file name', () {
    expect(statementFileName(DateTime(2026, 12, 6)), 'Metro statement 2026-12-06.pdf');
  });

  test('rows, oldest first', () {
    final rows = statementRows(h);
    expect(rows.first, ['15 Jul 2026', '8 PM', 'Uttara South to Kazipara', '27*', '', '58']);
    expect(rows[3], ['12 Aug 2026', '3 PM', 'Recharge at Uttara Center', '', '100', '113']);
    expect(rows.last, ['27 Sep 2026', '2 PM', 'Pallabi to Agargaon', '27', '', '10']);
  });

  test('rows are plain ASCII', () {
    for (final cell in statementRows(h).expand((r) => r)) {
      expect(cell, matches(RegExp(r'^[\x20-\x7E]*$')));
    }
  });

  test('record without a time shows dashes', () {
    // Review Focus 5
    const bad = CardTransaction(
        fromStation: 60, toStation: 80, balanceAfter: 13, rawHex: '08 52 10 00 00 00 00 01 3C 01 50 0D 00 00 03 31');
    expect(statementRows(buildHistory([bad])).single.sublist(0, 2), ['-', '-']);
  });

  for (final n in [0, 1, 10]) {
    test('builds a PDF with $n records', () async {
      // 0 records = Review Focus 1
      final bytes = await buildStatementPdf(card: sampleReading(), entries: h.take(n).toList());
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  }

  test('a years-long history (800 records, past the PDF library default of 20 pages) still builds', () async {
    final years = buildHistory([for (var c = 1700; c > 100; c -= 2) syntheticRecord(counter: c)]);
    final bytes = await buildStatementPdf(card: sampleReading(), entries: years);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('a long history runs over several pages', () async {
    final long = buildHistory([for (var c = 200; c > 80; c -= 2) syntheticRecord(counter: c)]); // 60 records
    final big = await buildStatementPdf(card: sampleReading(), entries: long);
    final small = await buildStatementPdf(card: sampleReading(), entries: h);
    expect(big.length, greaterThan(small.length));
  });
}
