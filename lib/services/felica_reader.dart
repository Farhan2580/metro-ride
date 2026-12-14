// Reads an MRT Pass / Rapid Pass card over NFC.
//
// The cards use Sony FeliCa (NFC-F). We send the standard FeliCa
// "Read Without Encryption" command and only READ. We never write to the card.
//
// IMPORTANT FOR BEGINNERS: the service code and the byte positions below come
// from community reverse-engineering of Dhaka metro cards, not from an
// official document. Check them with your own card:
//   1. Tap your card in the app.
//   2. Compare the balance with the number shown on the metro gate.
//   3. If it is wrong, open Card > "Show raw card data" and compare the bytes
//      with an open-source reader on GitHub (search "MRT Buddy").

import 'dart:typed_data';

import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';

import '../models.dart';

class FelicaSettings {
  /// Service that holds the travel history (little-endian in the command).
  static const int historyServiceCode = 0x220F;

  /// How many history blocks to read (each block = one record).
  static const int blocksToRead = 10;

  /// Blocks per command; small batches work on more phones.
  static const int blocksPerCommand = 4;

  // Byte positions inside each 16-byte history block.
  static const int fromStationByte = 8;
  static const int toStationByte = 10;
  static const int balanceStartByte = 11; // 3 bytes, little-endian
}

class NfcUnavailable implements Exception {
  final String message;
  NfcUnavailable(this.message);
  @override
  String toString() => message;
}

class FelicaReader {
  /// Waits for a card, reads it and returns the result.
  static Future<CardReading> readCard() async {
    final availability = await FlutterNfcKit.nfcAvailability;
    if (availability == NFCAvailability.not_supported) {
      throw NfcUnavailable('This phone has no NFC. Try the demo card instead.');
    }
    if (availability == NFCAvailability.disabled) {
      throw NfcUnavailable('NFC is turned off. Turn it on in phone Settings.');
    }

    try {
      final tag = await FlutterNfcKit.poll(
        timeout: const Duration(seconds: 15),
        readIso18092: true, // needed for FeliCa cards
        // The system beep made riders lift the card mid-read; the app buzzes
        // when it's done instead. Metro cards hold no NDEF, so skip that check.
        androidPlatformSound: false,
        androidCheckNDEF: false,
        iosAlertMessage: 'Hold your metro card near the phone',
      );

      if (tag.type != NFCTagType.iso18092) {
        throw NfcUnavailable('This is not a metro card. Try again.');
      }

      final idm = _hexToBytes(tag.id);
      final blocks = <Uint8List>[];
      for (var start = 0;
          start < FelicaSettings.blocksToRead;
          start += FelicaSettings.blocksPerCommand) {
        final count = (FelicaSettings.blocksToRead - start)
            .clamp(1, FelicaSettings.blocksPerCommand);
        final command = buildReadCommand(idm, start, count);
        final Uint8List response = await FlutterNfcKit.transceive(command);
        blocks.addAll(parseReadResponse(response));
      }

      final transactions = blocks.map(parseBlock).toList();
      return CardReading(
        cardId: tag.id.toUpperCase(),
        readAt: DateTime.now(),
        balance: transactions.isEmpty ? 0 : transactions.first.balanceAfter,
        transactions: transactions,
      );
    } finally {
      await FlutterNfcKit.finish();
    }
  }

  /// FeliCa "Read Without Encryption" (command code 0x06).
  static Uint8List buildReadCommand(Uint8List idm, int firstBlock, int count) {
    final bytes = <int>[
      0x00, // length, filled in below
      0x06, // command: Read Without Encryption
      ...idm, // 8-byte card ID
      0x01, // number of services
      FelicaSettings.historyServiceCode & 0xFF, // service code, low byte first
      (FelicaSettings.historyServiceCode >> 8) & 0xFF,
      count, // number of blocks
    ];
    for (var i = 0; i < count; i++) {
      bytes.add(0x80); // 2-byte block list element
      bytes.add(firstBlock + i);
    }
    bytes[0] = bytes.length;
    return Uint8List.fromList(bytes);
  }

  /// Response: [len][0x07][IDm x8][status1][status2][count][16 bytes x count]
  static List<Uint8List> parseReadResponse(Uint8List r) {
    if (r.length < 13 || r[1] != 0x07) {
      throw NfcUnavailable(
          'Unexpected reply from the card. Hold it still and retry.');
    }
    final status1 = r[10];
    final status2 = r[11];
    if (status1 != 0x00) {
      throw NfcUnavailable(
          'Card refused the read (status ${_hex(status1)} ${_hex(status2)}).');
    }
    final count = r[12];
    final out = <Uint8List>[];
    for (var i = 0; i < count; i++) {
      final start = 13 + i * 16;
      if (start + 16 > r.length) break;
      out.add(Uint8List.sublistView(r, start, start + 16));
    }
    return out;
  }

  /// Turns one 16-byte history block into a transaction.
  static CardTransaction parseBlock(Uint8List b) {
    const s = FelicaSettings.balanceStartByte;
    final balance = b[s] | (b[s + 1] << 8) | (b[s + 2] << 16);
    return CardTransaction(
      fromStation: b[FelicaSettings.fromStationByte],
      toStation: b[FelicaSettings.toStationByte],
      balanceAfter: balance,
      rawHex: b.map(_hex).join(' '),
    );
  }

  /// A made-up card so you can try the app without a real card or NFC.
  static CardReading demoCard({int balance = 340}) {
    return CardReading(
      cardId: 'DEMO000000004821',
      readAt: DateTime.now(),
      balance: balance,
      isDemo: true,
      transactions: [
        CardTransaction(
            fromStation: 10,
            toStation: 95,
            balanceAfter: balance,
            rawHex: 'demo'),
        CardTransaction(
            fromStation: 95,
            toStation: 10,
            balanceAfter: balance + 50,
            rawHex: 'demo'),
        CardTransaction(
            fromStation: 10,
            toStation: 95,
            balanceAfter: balance + 100,
            rawHex: 'demo'),
      ],
    );
  }

  static Uint8List _hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    return Uint8List.fromList([
      for (var i = 0; i + 1 < clean.length; i += 2)
        int.parse(clean.substring(i, i + 2), radix: 16),
    ]);
  }

  static String _hex(int v) =>
      v.toRadixString(16).padLeft(2, '0').toUpperCase();
}
