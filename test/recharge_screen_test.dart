import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/screens/recharge_screen.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/sounds.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = AppStore.instance;

  /// The sample card (Tk 10, about Tk 37.50 a riding day) on a 384 dp phone.
  Future<void> open(WidgetTester tester, {int pending = 0, double text = 1, bool still = false}) async {
    SharedPreferences.setMockInitialValues({});
    await store.load();
    await store.addReading(sampleReading());
    await store.setPendingRecharge(pending);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: TextScaler.linear(text), disableAnimations: still),
      child: const MaterialApp(home: RechargeScreen()),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text(text));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(); // the card being switched out leaves on this frame
  }

  testWidgets('a low card: says what it needs, offers amounts, and says how long each lasts', (tester) async {
    await open(tester);
    expect(find.text('Add at least Tk 8 to ride the shortest trip.'), findsOneWidget);
    expect(find.text('Recharge without the queue'), findsOneWidget);
    for (final chip in ['Tk 100', 'Tk 200', 'Tk 500', 'Tk 1000', 'Other']) {
      expect(find.text(chip), findsOneWidget, reason: chip);
    }
    expect(find.text('Tk 500 is about 13 days of riding for you.'), findsOneWidget); // 500 / 37.5
    expect(find.text('Pay on Rapid Pass'), findsOneWidget);
    expect(find.text("I've paid Tk 500"), findsOneWidget);
    await tapText(tester, 'Tk 200');
    expect(find.text('Tk 200 is about 5 days of riding for you.'), findsOneWidget);
    expect(find.text("I've paid Tk 200"), findsOneWidget);
  });

  testWidgets('"Other" takes any amount', (tester) async {
    await open(tester);
    await tapText(tester, 'Other');
    await tester.enterText(find.byType(TextField), '750');
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("I've paid Tk 750"), findsOneWidget);
    expect(find.text('Tk 750'), findsOneWidget);
  });

  testWidgets('"I\'ve paid" marks the money as waiting, and the page moves on to the AVM', (tester) async {
    await open(tester);
    await tapText(tester, "I've paid Tk 500");
    expect(store.pendingRecharge, 500);
    expect(find.text('Tk 500 is waiting at the station'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000)); // back to the balance
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Tk 500 waiting at an AVM'), findsOneWidget);
    expect(find.text('After the AVM tap: Tk 510'), findsOneWidget);
    expect(find.text('Tk 500 is waiting at the station'), findsOneWidget);
    expect(find.text('Read card now'), findsOneWidget);
    expect(find.text('How much to add?'), findsNothing);
  });

  testWidgets('with money already waiting, paying online is still offered, and paying more adds to it',
      (tester) async {
    await open(tester, pending: 100);
    await tester.scrollUntilVisible(find.text('Pay on Rapid Pass'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Pay on Rapid Pass'), findsOneWidget);
    expect(find.text('Add more online'), findsOneWidget);
    await tapText(tester, "I've paid Tk 500 more");
    expect(store.pendingRecharge, 600);
    expect(find.text('Tk 600 is waiting at the station'), findsOneWidget);
  });

  testWidgets('a read that shows the money arrived says so, and Done goes back to the start', (tester) async {
    await open(tester, pending: 500);
    final sample = sampleReading();
    await store.addReading(CardReading(
        cardId: sample.cardId, readAt: DateTime(2026, 12, 7, 9), balance: 510, transactions: sample.transactions));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(store.pendingRecharge, 0);
    expect(find.text('Tk 500 reached your card'), findsOneWidget);
    expect(find.text('Balance now Tk 510.'), findsOneWidget);
    await tapText(tester, 'Done');
    expect(find.text('How much to add?'), findsOneWidget);
  });

  group('sounds', () {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<String> played;
    setUp(() {
      played = [];
      messenger.setMockMethodCallHandler(Sounds.channel, (call) async {
        if (call.method == 'play') played.add((call.arguments as Map)['name'] as String);
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(Sounds.channel, null));

    testWidgets('"I\'ve paid" gives a soft note', (tester) async {
      await open(tester);
      await tapText(tester, "I've paid Tk 500");
      expect(played, ['paid']);
    });

    testWidgets('money landing on the card gives a bright one', (tester) async {
      await open(tester, pending: 500);
      final sample = sampleReading();
      await store.addReading(CardReading(
          cardId: sample.cardId, readAt: DateTime(2026, 12, 7, 9), balance: 510, transactions: sample.transactions));
      await tester.pump();
      expect(played, ['landed']);
    });
  });

  testWidgets('Clear forgets the waiting money; Change amount sets a new one', (tester) async {
    await open(tester, pending: 500);
    await tapText(tester, 'Change amount');
    await tester.enterText(find.byType(TextField), '300');
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(seconds: 1));
    expect(store.pendingRecharge, 300);
    await tapText(tester, 'Clear');
    expect(store.pendingRecharge, 0);
    expect(find.text('How much to add?'), findsOneWidget);
  });

  testWidgets('the low-balance alert is still here', (tester) async {
    await open(tester);
    await tester.scrollUntilVisible(find.text('Low-balance alert'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Low-balance alert'), findsOneWidget);
  });

  for (final pending in [0, 500]) {
    testWidgets('fits a phone with large text (${pending == 0 ? 'nothing' : 'Tk $pending'} waiting)', (tester) async {
      await open(tester, pending: pending, text: 1.3);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('with reduced motion nothing moves on its own', (tester) async {
    await open(tester, pending: 500, still: true);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
