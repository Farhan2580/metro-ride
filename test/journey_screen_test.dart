import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/screens/journey_screen.dart';
import 'package:metro_sathi/services/alert_book.dart';
import 'package:metro_sathi/services/service_alerts.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpJourney(WidgetTester tester, {bool withCard = true, bool phoneSize = false}) async {
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    if (withCard) await AppStore.instance.addReading(sampleReading());
    // phoneSize: a Samsung A53 (1080 x 2400 px at 2.8125 = 384 dp wide).
    tester.view.physicalSize = phoneSize ? const Size(1080, 2400) : const Size(1080, 3000);
    tester.view.devicePixelRatio = phoneSize ? 2.8125 : 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: JourneyScreen())));
    await tester.pumpAndSettle();
  }

  Finder inField(String key, String text) =>
      find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(text));

  testWidgets('opens on your last trip with its exact fare', (tester) async {
    await pumpJourney(tester);
    expect(inField('route-from', 'Pallabi'), findsOneWidget);
    expect(inField('route-to', 'Agargaon'), findsOneWidget);
    expect(find.text('Tk 30'), findsOneWidget);
    expect(find.text('From your trips'), findsOneWidget);
    expect(find.text('Design 1'), findsNothing);
  });

  testWidgets('shows the next trains and the ride stop by stop, with no design picker', (tester) async {
    await pumpJourney(tester);
    expect(find.textContaining('Take the train towards Motijheel', findRichText: true), findsOneWidget);
    expect(find.textContaining('from Pallabi'), findsOneWidget);
    expect(find.text('Board here'), findsOneWidget);
    expect(find.text('Get off here'), findsOneWidget);
    expect(find.text('Kazipara'), findsOneWidget);
    expect(find.text('Mockup: try both, then pick one'), findsNothing);
    expect(find.text('Design 2'), findsNothing);
  });

  testWidgets('the fare card fits a phone-width screen', (tester) async {
    await pumpJourney(tester, phoneSize: true);
    final chip = tester.getRect(find.text('From your trips'));
    final pass = tester.getRect(find.text('With MRT / Rapid Pass'));
    expect(chip.overlaps(pass), isFalse);
    await pumpJourney(tester, withCard: false, phoneSize: true);
    expect(tester.getRect(find.text('Estimate')).overlaps(tester.getRect(find.text('With MRT / Rapid Pass'))), isFalse);
  });

  testWidgets('without a card it shows the whole line as an estimate', (tester) async {
    await pumpJourney(tester, withCard: false);
    expect(inField('route-from', 'Uttara North'), findsOneWidget);
    expect(inField('route-to', 'Motijheel'), findsOneWidget);
    expect(find.text('Tk 100'), findsOneWidget);
    expect(find.text('Estimate'), findsOneWidget);
  });

  testWidgets('swap turns the trip around', (tester) async {
    await pumpJourney(tester);
    await tester.tap(find.byTooltip('Swap stations'));
    await tester.pumpAndSettle();
    expect(inField('route-from', 'Agargaon'), findsOneWidget);
    expect(inField('route-to', 'Pallabi'), findsOneWidget);
  });

  testWidgets('picking a station from the line', (tester) async {
    await pumpJourney(tester);
    await tester.tap(find.byKey(const ValueKey('route-from')));
    await tester.pumpAndSettle();
    expect(find.text('Where do you board?'), findsOneWidget);
    await tester.tap(find.text('Farmgate'));
    await tester.pumpAndSettle();
    expect(inField('route-from', 'Farmgate'), findsOneWidget);
  });

  group('metro service alerts', () {
    final mon = DateTime.utc(2027, 3, 8, 4); // 10 am in Dhaka
    final book = AlertBook.instance;

    Future<void> withAlert(Map<String, String> data, String title) async {
      SharedPreferences.setMockInitialValues({});
      book.clock = () => mon;
      await book.load();
      await book.add(ServiceAlert.fromPush(id: 'a', title: title, data: data, sentAt: mon));
    }

    tearDown(() => book.clock = DateTime.now);

    testWidgets('a trip from a closed station is warned about', (tester) async {
      await withAlert({'kind': 'stations', 'stations': 'Pallabi'}, 'Pallabi closed');
      await pumpJourney(tester);
      expect(find.text('Pallabi is closed now: trains pass without stopping.'), findsOneWidget);
    });

    testWidgets('while the metro is closed, Journey says so', (tester) async {
      await withAlert({'kind': 'closed'}, 'No metro today');
      await pumpJourney(tester);
      expect(find.text('No trains now: No metro today.'), findsOneWidget);
    });
  });
}
