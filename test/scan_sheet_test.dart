import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/sounds.dart';
import 'package:metro_sathi/widgets/scan_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  group('sounds', () {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final store = AppStore.instance;
    late List<String> played;
    late Future<CardReading> Function() realRead;

    setUp(() {
      played = [];
      realRead = store.readCard;
      SharedPreferences.setMockInitialValues({});
      messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      messenger.setMockMethodCallHandler(Sounds.channel, (call) async {
        if (call.method == 'play') played.add((call.arguments as Map)['name'] as String);
        return null;
      });
    });
    tearDown(() {
      store.readCard = realRead;
      messenger.setMockMethodCallHandler(Sounds.channel, null);
    });

    Future<void> read(WidgetTester tester) async {
      await store.load();
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(body: TextButton(onPressed: () => showScanSheet(c), child: const Text('Read'))),
        ),
      ));
      await tester.tap(find.text('Read'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('a card read rings the read sound', (tester) async {
      store.readCard = () async => sampleReading();
      await read(tester);
      await tester.pump(const Duration(seconds: 2)); // the sheet closes itself
      expect(played, ['card_read']);
    });

    testWidgets('a read that fails sounds different', (tester) async {
      store.readCard = () async => throw Exception('Tag was lost');
      await read(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(played, ['card_error']);
    });
  });
}
