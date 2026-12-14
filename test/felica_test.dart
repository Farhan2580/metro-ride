// Run with: flutter test
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/felica_reader.dart';

void main() {
  test('builds a correct Read Without Encryption command', () {
    final idm = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
    final cmd = FelicaReader.buildReadCommand(idm, 0, 2);
    // length, command, IDm(8), 1 service, service code LE, 2 blocks, 2x(0x80, n)
    expect(cmd, [18, 0x06, 1, 2, 3, 4, 5, 6, 7, 8, 1, 0x0F, 0x22, 2, 0x80, 0, 0x80, 1]);
    expect(cmd[0], cmd.length);
  });

  test('reads balance and stations from a block', () {
    final block = Uint8List(16);
    block[8] = 10; // from
    block[10] = 95; // to
    // balance 340 = 0x000154, little-endian
    block[11] = 0x54;
    block[12] = 0x01;
    block[13] = 0x00;
    final t = FelicaReader.parseBlock(block);
    expect(t.fromStation, 10);
    expect(t.toStation, 95);
    expect(t.balanceAfter, 340);
  });

  test('splits a card reply into 16-byte blocks', () {
    final reply = Uint8List(13 + 32);
    reply[0] = reply.length;
    reply[1] = 0x07;
    reply[10] = 0x00; // status 1 OK
    reply[11] = 0x00;
    reply[12] = 2; // two blocks
    reply[13] = 0xAA;
    reply[29] = 0xBB;
    final blocks = FelicaReader.parseReadResponse(reply);
    expect(blocks.length, 2);
    expect(blocks[0][0], 0xAA);
    expect(blocks[1][0], 0xBB);
  });
}
