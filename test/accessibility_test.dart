import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/screens/card_screen.dart';
import 'package:metro_sathi/screens/home_screen.dart';
import 'package:metro_sathi/screens/journey_screen.dart';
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
    await AppStore.instance.addReading(sampleReading());
  });

  /// A 384 dp wide phone with text made 1.3 times bigger.
  Future<void> onPhoneWithLargeText(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.8125;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
  }

  testWidgets('a screen reader hears the card', (tester) async {
    final handle = tester.ensureSemantics();
    await onPhoneWithLargeText(tester, MetroCard(card: sampleReading()));
    expect(find.bySemanticsLabel('MRT Pass ending CDEF, balance Tk 10'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Home fits with large text', (tester) async {
    await onPhoneWithLargeText(tester, const HomeScreen());
  });

  testWidgets('Card fits with large text', (tester) async {
    await onPhoneWithLargeText(tester, const CardScreen());
  });

  testWidgets('Journey fits with large text', (tester) async {
    await onPhoneWithLargeText(tester, const JourneyScreen());
  });

  // A new rider has read no card yet: Home offers the demo card beside the
  // read button, and Journey starts from Uttara North.
  Future<void> noCardYet() async {
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
  }

  testWidgets('Home fits with large text before any card is read', (tester) async {
    await noCardYet();
    await onPhoneWithLargeText(tester, const HomeScreen());
    expect(find.text('Try demo card'), findsOneWidget);
  });

  testWidgets('Journey fits with large text before any card is read', (tester) async {
    await noCardYet();
    await onPhoneWithLargeText(tester, const JourneyScreen());
  });
}
