import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/widgets/scan_sheet.dart';

void main() {
  test('a poll timeout tells the rider where to hold the card', () {
    expect(friendlyScanError('PlatformException(408, Polling tag timeout, null, null)'), contains('No card found'));
  });

  test('a lost tag tells the rider to hold still', () {
    expect(friendlyScanError('Tag was lost'), contains('moved before the read finished'));
  });

  test('no message at all', () {
    expect(friendlyScanError(null), 'Something went wrong. Try again.');
  });

  test('messages already written for riders come back unchanged', () {
    expect(friendlyScanError('NFC is turned off. Turn it on in phone Settings.'),
        'NFC is turned off. Turn it on in phone Settings.');
  });
}
