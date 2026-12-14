// The travel statement as a PDF. The built-in Helvetica covers plain Latin
// text only, so everything written here is plain ASCII (no arrows, bullets or
// dashes). A Bangla statement will need a bundled font with Bengali shaping.

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/stations.dart';
import '../models.dart';
import 'date_text.dart';
import 'trip_history.dart';

const _green = PdfColor.fromInt(0xFF0F5C4D);
const _mint = PdfColor.fromInt(0xFFE6F2EE);
const _ink = PdfColor.fromInt(0xFF14211D);
const _muted = PdfColor.fromInt(0xFF4A5752);
const _rule = PdfColor.fromInt(0xFFD5DDD8);
const _zebra = PdfColor.fromInt(0xFFF6F8F7);

String _two(int n) => n.toString().padLeft(2, '0');

String statementFileName(DateTime d) => 'Metro statement ${d.year}-${_two(d.month)}-${_two(d.day)}.pdf';

/// Table rows, oldest first: date, hour, details, fare, recharge, balance.
List<List<String>> statementRows(List<HistoryEntry> entries) => [
      for (final e in entries.reversed)
        [
          e.when == null ? '-' : shortDate(e.when!, alwaysYear: true),
          e.when == null ? '-' : hourLabel(e.when!),
          e.isRecharge
              ? 'Recharge at ${stationName(e.tx.fromStation)}'
              : '${stationName(e.tx.fromStation)} to ${stationName(e.tx.toStation)}',
          e.fare == null ? '' : '${e.fare}${e.fareIsBorrowed ? '*' : ''}',
          e.rechargeAmount == null ? '' : '${e.rechargeAmount}',
          '${e.tx.balanceAfter}',
        ],
    ];

String _clock(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '$h:${_two(d.minute)} ${d.hour < 12 ? 'AM' : 'PM'}';
}

Future<Uint8List> buildStatementPdf({
  required CardReading card,
  required List<HistoryEntry> entries,
  PdfPageFormat format = PdfPageFormat.a4,
  DateTime? madeAt,
}) {
  final made = madeAt ?? DateTime.now();
  final s = HistorySummary.of(entries);
  final rows = statementRows(entries);

  pw.Widget fact(String label, String value) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
          pw.SizedBox(height: 3),
          pw.Text(value, style: const pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _ink)),
        ],
      );

  pw.Widget cell(String t, {bool right = false, bool head = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: pw.Text(
          t,
          textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
          style: head
              ? const pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white)
              : const pw.TextStyle(fontSize: 9, color: _ink),
        ),
      );

  final doc = pw.Document(title: 'Metro travel statement', author: 'Dhaka Metro Ride');
  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      // The trip log holds up to 5000 records (about 160 pages); the library
      // stops at 20 pages unless told otherwise.
      maxPages: 400,
      margin: const pw.EdgeInsets.fromLTRB(40, 40, 40, 32),
      theme: pw.ThemeData.withFont(base: pw.Font.helvetica(), bold: pw.Font.helveticaBold()),
      footer: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Dhaka Metro Ride', style: const pw.TextStyle(fontSize: 8, color: _muted)),
            pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
          ],
        ),
      ),
      build: (ctx) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Metro travel statement',
                      style: const pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: _green)),
                  pw.SizedBox(height: 4),
                  pw.Text('${card.isDemo ? 'Demo card' : 'MRT Pass'}, card ID ${groupedCardId(card.cardId)}',
                      style: const pw.TextStyle(fontSize: 10.5, color: _ink)),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('Dhaka Metro Ride', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _ink)),
                pw.Text('Made on ${shortDate(made, alwaysYear: true)}, ${_clock(made)}',
                    style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(height: 2, color: _green),
        pw.SizedBox(height: 14),
        pw.Row(
          children: [
            pw.Expanded(
              flex: 4,
              child: fact(
                'Period',
                s.from == null
                    ? 'Dates not on card'
                    : '${shortDate(s.from!, alwaysYear: true)} to ${shortDate(s.to!, alwaysYear: true)}',
              ),
            ),
            pw.Expanded(flex: 3, child: fact('Balance at last scan', 'Tk ${card.balance}')),
            pw.Expanded(flex: 3, child: fact('Last scanned', shortDate(card.readAt, alwaysYear: true))),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: const pw.BoxDecoration(color: _mint, borderRadius: pw.BorderRadius.all(pw.Radius.circular(6))),
          child: pw.Row(
            children: [
              pw.Expanded(child: fact('Trips', '${s.trips}')),
              pw.Expanded(child: fact('Spent on fares', 'Tk ${s.fares}')),
              pw.Expanded(child: fact('Recharged', 'Tk ${s.recharged}')),
              pw.Expanded(child: fact('Saved with the pass', 'Tk ${s.saved}')),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Table(
          columnWidths: const {
            0: pw.FixedColumnWidth(74),
            1: pw.FixedColumnWidth(44),
            2: pw.FlexColumnWidth(),
            3: pw.FixedColumnWidth(48),
            4: pw.FixedColumnWidth(58),
            5: pw.FixedColumnWidth(52),
          },
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _rule, width: 0.5)),
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: _green),
              children: [
                cell('Date', head: true),
                cell('Time', head: true),
                cell('Details', head: true),
                cell('Fare', right: true, head: true),
                cell('Recharge', right: true, head: true),
                cell('Balance', right: true, head: true),
              ],
            ),
            for (var i = 0; i < rows.length; i++)
              pw.TableRow(
                decoration: i.isOdd ? const pw.BoxDecoration(color: _zebra) : null,
                children: [
                  for (var c = 0; c < 6; c++) cell(rows[i][c], right: c >= 3),
                ],
              ),
          ],
        ),
        if (rows.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 10),
            child: pw.Text('No trips on this card yet.', style: const pw.TextStyle(fontSize: 10, color: _muted)),
          ),
        pw.SizedBox(height: 14),
        for (final note in [
          'Amounts are in taka. Fares are what the card charged, after the 10% pass discount.',
          'Times are to the hour. The card does not store minutes.',
          if (entries.any((e) => e.fareIsBorrowed)) '* Fare taken from another trip on the same route.',
          'Made by Dhaka Metro Ride from the records stored on your card. This is not an official DMTCL document.',
        ])
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Text(note, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
          ),
      ],
    ),
  );
  return doc.save();
}
