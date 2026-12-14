// A sample MRT Pass as the card stores it, newest record first: 8 trips and
// 2 recharges between July and September 2026. Used across the tests.

import 'dart:typed_data';

import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/felica_reader.dart';

const List<String> sampleRawRecords = [
  '08 52 10 00 35 3B 70 01 4B 01 32 0A 00 00 03 3D',
  '08 52 10 00 35 2A 70 01 50 01 32 25 00 00 03 3B',
  '08 52 10 00 35 0D 70 01 3C 01 50 49 00 00 03 39',
  '1D 60 02 01 35 0D 70 01 3C 00 00 64 00 00 03 37',
  '08 52 10 00 35 0C A0 01 50 01 3C 32 00 00 03 36',
  '08 52 10 00 35 0C 78 01 55 01 3C 4D 00 00 03 34',
  '1D 60 02 01 35 0C 78 01 55 00 00 71 00 00 03 32',
  '08 52 10 00 35 0C 50 01 3C 01 50 0D 00 00 03 31',
  '08 52 10 00 34 FB 68 01 3C 01 4B 28 00 00 03 2F',
  '08 52 10 00 34 EF A0 01 50 01 3C 3A 00 00 03 2D',
];

const sampleCardId = '0123456789ABCDEF';

Uint8List _bytes(String hex) => Uint8List.fromList([for (final p in hex.split(' ')) int.parse(p, radix: 16)]);

List<CardTransaction> sampleRecords() => [for (final r in sampleRawRecords) FelicaReader.parseBlock(_bytes(r))];

CardReading sampleReading({List<CardTransaction>? records, DateTime? readAt}) => CardReading(
      cardId: sampleCardId,
      readAt: readAt ?? DateTime(2026, 12, 6, 14, 49),
      balance: 10,
      transactions: records ?? sampleRecords(),
    );

/// A trip record built byte by byte, as the card would store it.
CardTransaction syntheticRecord({
  required int counter,
  int from = 55,
  int to = 35,
  int balance = 100,
  DateTime? time,
}) {
  final t = time ?? DateTime(2026, 8, 12, 10);
  final v = ((t.year - 2000) << 17) | (t.month << 13) | (t.day << 8) | (t.hour << 3);
  final b = Uint8List(16)
    ..setAll(0, [0x08, 0x52, 0x10, 0x00])
    ..[4] = (v >> 16) & 0xFF
    ..[5] = (v >> 8) & 0xFF
    ..[6] = v & 0xFF
    ..[7] = 0x01
    ..[8] = from
    ..[9] = 0x01
    ..[10] = to
    ..[11] = balance & 0xFF
    ..[12] = (balance >> 8) & 0xFF
    ..[13] = (balance >> 16) & 0xFF
    ..[14] = (counter >> 8) & 0xFF
    ..[15] = counter & 0xFF;
  return FelicaReader.parseBlock(b);
}
