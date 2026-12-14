import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/main.dart';
import 'package:metro_sathi/screens/notices_screen.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/ride.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    await AppStore.instance.addReading(sampleReading());
  });

  /// How visible a tab really is on screen (the fade's current value).
  double shown(WidgetTester tester, int tab) => tester
      .widget<FadeTransition>(
          find.descendant(of: find.byKey(ValueKey('tab-$tab')), matching: find.byType(FadeTransition)).first)
      .opacity
      .value;

  testWidgets('switching tabs fades the old one out and the new one in', (tester) async {
    await tester.pumpWidget(const MetroSathiApp());
    await tester.pumpAndSettle();
    expect(shown(tester, 0), 1);
    await tester.tap(find.byIcon(Icons.credit_card_outlined));
    await tester.pumpAndSettle();
    expect(shown(tester, 1), 1);
    expect(shown(tester, 0), 0);
    expect(find.text('My card'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    expect(shown(tester, 0), 1);
    expect(shown(tester, 1), 0);
    expect(find.text('Dhaka Metro Ride'), findsOneWidget);
    expect(find.text('Unofficial rider app'), findsOneWidget);
  });

  testWidgets('a running ride shows a bar on other tabs that leads back to Ride', (tester) async {
    final fixes = StreamController<Fix>();
    final ride = RideController.instance;
    addTearDown(() async {
      await ride.stop();
      await fixes.close();
    });
    await tester.pumpWidget(const MetroSathiApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('Ride running'), findsNothing);
    ride.startWith(fixes.stream);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300)); // the bar opens
    expect(find.textContaining('Ride running'), findsOneWidget);
    await tester.tap(find.textContaining('Ride running'));
    // The cockpit animates for as long as Ride shows, so wait a fixed time.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(shown(tester, 3), 1);
    expect(find.textContaining('Ride running'), findsNothing); // not on the Ride tab itself
  });

  testWidgets('every feature has its own tab', (tester) async {
    await tester.pumpWidget(const MetroSathiApp());
    await tester.pumpAndSettle();
    for (final label in ['Home', 'Card', 'Live', 'Ride', 'Journey']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)), findsOneWidget);
    }
  });

  testWidgets('the bell on Home opens Notices as its own page', (tester) async {
    await tester.pumpWidget(const MetroSathiApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notices'));
    await tester.pumpAndSettle();
    expect(find.text('Online recharge needs one AVM tap'), findsOneWidget);
    // The official link sits at the foot of the page, under Metro service.
    await tester.scrollUntilVisible(find.text('Official Rapid Pass notices'), 300,
        scrollable: find.descendant(of: find.byType(NoticesScreen), matching: find.byType(Scrollable)));
    expect(find.text('Official Rapid Pass notices'), findsOneWidget);
    expect(find.text('TIP'), findsNothing); // no all-caps tags
  });
}
