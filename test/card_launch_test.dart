import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet;
import 'package:metro_sathi/main.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/card_launch.dart';
import 'package:metro_sathi/services/felica_reader.dart';
import 'package:metro_sathi/widgets/scan_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('opening the app by holding a card reads it straight away', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    messenger.setMockMethodCallHandler(CardLaunch.channel, (call) async => call.method == 'launchedByCard');
    final never = Completer<CardReading>();
    AppStore.instance.readCard = () => never.future;
    addTearDown(() async {
      await AppStore.instance.cancelScan();
      AppStore.instance.readCard = FelicaReader.readCard;
      messenger.setMockMethodCallHandler(CardLaunch.channel, null);
    });

    await tester.pumpWidget(const MetroSathiApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Hold your card on the back of the phone'), findsOneWidget);
  });

  testWidgets('a card left on the phone after a read does not start read after read', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    messenger.setMockMethodCallHandler(CardLaunch.channel, (call) async => false);
    var reads = 0;
    AppStore.instance.readCard = () async {
      reads++;
      return CardReading(cardId: '0102030405060708', readAt: DateTime(2026, 12, 14, 9), balance: 120, transactions: const []);
    };
    var now = DateTime(2026, 12, 14, 9);
    scanClock = () => now;
    addTearDown(() {
      AppStore.instance.readCard = FelicaReader.readCard;
      scanClock = DateTime.now;
      messenger.setMockMethodCallHandler(CardLaunch.channel, null);
    });

    // Android telling the open app that a card is on the phone.
    Future<void> cardFound() async {
      await messenger.handlePlatformMessage(
        CardLaunch.channel.name,
        CardLaunch.channel.codec.encodeMethodCall(const MethodCall('cardTapped')),
        (_) {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.pumpWidget(const MetroSathiApp());
    await tester.pump();
    await cardFound();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(reads, 1);

    // The read let go of the card, which is still there: Android finds it again.
    await cardFound();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(reads, 1);

    // The sheet closes by itself after the tick; the card is found once more.
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BottomSheet), findsNothing);
    now = now.add(const Duration(seconds: 1));
    await cardFound();
    expect(find.byType(BottomSheet), findsNothing);
    expect(reads, 1);

    // Lifted and held to the phone again a little later: a fresh read.
    now = now.add(const Duration(seconds: 4));
    await cardFound();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(reads, 2);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));

    // The phone's clock is set back an hour: card reads must still work.
    now = now.subtract(const Duration(hours: 1));
    await cardFound();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(reads, 3);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
  });
}
