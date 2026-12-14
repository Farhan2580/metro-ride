import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/widgets/metro_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
  });

  Widget host(Widget card) => MaterialApp(home: Center(child: SizedBox(width: 360, child: card)));

  test('the sky follows the clock', () {
    final moods = [for (final h in [4, 5, 9, 10, 15, 16, 18, 19, 23]) moodAt(DateTime(2026, 12, 13, h))];
    expect(moods, [
      SkyMood.night,
      SkyMood.morning,
      SkyMood.morning,
      SkyMood.day,
      SkyMood.day,
      SkyMood.evening,
      SkyMood.evening,
      SkyMood.night,
      SkyMood.night,
    ]);
  });

  testWidgets('shows the balance and the end of the card number', (tester) async {
    await tester.pumpWidget(host(MetroCard(card: sampleReading())));
    await tester.pumpAndSettle();
    expect(find.text('Tk 10'), findsOneWidget);
    expect(find.textContaining('CDEF', findRichText: true), findsOneWidget);
  });

  testWidgets('tapping turns it over to the card number', (tester) async {
    final card = sampleReading();
    await tester.pumpWidget(host(MetroCard(card: card, backFacts: const [('Scans saved', '1')])));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MetroCard));
    await tester.pumpAndSettle();
    expect(find.text('Card number'), findsOneWidget);
    expect(find.text('0123 4567 89AB CDEF'), findsOneWidget);
    expect(find.text('Scans saved'), findsOneWidget);
  });

  test('back facts: the balance measured against your riding days', () async {
    await AppStore.instance.addReading(sampleReading());
    // Tk 10 against Tk 37.50 an average riding day.
    expect(cardBackFacts(sampleReading()), contains(('Balance lasts', 'Less than a day')));
    expect(cardBackFacts(sampleReading()), contains(('Scans saved', '1')));
  });

  test('back facts: not known without trips', () async {
    final empty = sampleReading(records: const []);
    await AppStore.instance.addReading(empty);
    expect(cardBackFacts(empty), contains(('Balance lasts', 'Not known yet')));
  });

  testWidgets('picture only draws no text', (tester) async {
    await tester.pumpWidget(host(const MetroCard(showDetails: false)));
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsNothing);
    expect(find.byType(RichText), findsNothing);
  });
}
