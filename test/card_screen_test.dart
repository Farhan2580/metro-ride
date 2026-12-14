import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/screens/card_screen.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/statement_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    await AppStore.instance.addReading(sampleReading());
  });

  Future<void> pumpCard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // Clipboard and haptics go to the platform; answer them here.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: CardScreen())));
    await tester.pumpAndSettle();
  }

  testWidgets('shows station names, more records and details', (tester) async {
    await pumpCard(tester);
    expect(find.text('Pallabi'), findsOneWidget);
    expect(find.text('Download statement (PDF)'), findsOneWidget);
    expect(find.text('8 trips, Tk 225 on fares'), findsOneWidget);
    await tester.tap(find.text('Show 5 older records'));
    await tester.pumpAndSettle();
    expect(find.text('Pallabi'), findsNWidgets(2));
    expect(find.text('Show fewer'), findsOneWidget);
    await tester.tap(find.text('Pallabi').first);
    await tester.pumpAndSettle();
    expect(find.text('Tk 27 with your pass. A single ticket costs Tk 30.'), findsOneWidget);
    expect(find.text('Tk 37 before, Tk 10 after'), findsOneWidget);
  });

  testWidgets('copy shows Copied for 2 seconds', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('Copy card record (for a lost card)'));
    await tester.pump();
    expect(find.text('Copied'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Copy card record (for a lost card)'), findsOneWidget);
  });

  testWidgets('new card with no trips', (tester) async {
    // Review Focus 1
    SharedPreferences.setMockInitialValues({});
    await AppStore.instance.load();
    await AppStore.instance.addReading(sampleReading(records: const []));
    await pumpCard(tester);
    expect(find.text('No trips on this card yet. They show up after your first ride.'), findsOneWidget);
    expect(find.text('Download statement (PDF)'), findsNothing);
  });

  testWidgets('an open trip stays open when a new scan adds a newer record', (tester) async {
    await pumpCard(tester);
    await tester.tap(find.text('Pallabi').first);
    await tester.pumpAndSettle();
    expect(find.text('Tk 37 before, Tk 10 after'), findsOneWidget);
    // A recharge after the last trip arrives on top of the list.
    await AppStore.instance.addReading(sampleReading(records: [
      syntheticRecord(counter: 0x033E, from: 50, to: 0, balance: 60, time: DateTime(2026, 9, 28, 9)),
      ...sampleRecords(),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('Tk 37 before, Tk 10 after'), findsOneWidget);
  });

  testWidgets('trips can be backed up and restored', (tester) async {
    await pumpCard(tester);
    expect(find.text('Back up trips to Downloads'), findsOneWidget);
    expect(find.text('Restore from a backup'), findsOneWidget);
  });

  testWidgets('restoring says so when it brings back money waiting at an AVM', (tester) async {
    final store = AppStore.instance;
    await store.setPendingRecharge(100);
    final saved = store.backupJson(); // the same trips, plus Tk 100 waiting
    await store.setPendingRecharge(0);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        StatementFiles.channel, (call) async => call.method == 'pickTextFile' ? saved : null);
    addTearDown(() => messenger.setMockMethodCallHandler(StatementFiles.channel, null));
    await pumpCard(tester);
    await tester.tap(find.text('Restore from a backup'));
    await tester.pumpAndSettle();
    expect(find.text('Tk 100 is waiting at an AVM.'), findsOneWidget);
    expect(find.text('Nothing new in that backup.'), findsNothing);
    expect(store.pendingRecharge, 100);
  });

  testWidgets('the statement download sits at the bottom, under the trips', (tester) async {
    await pumpCard(tester);
    final download = tester.getTopLeft(find.text('Download statement (PDF)')).dy;
    expect(download, greaterThan(tester.getTopLeft(find.textContaining('Your card keeps only its last 10')).dy));
    expect(download, lessThan(tester.getTopLeft(find.text('Copy card record (for a lost card)')).dy));
    expect(find.textContaining('as a PDF to share or print'), findsOneWidget);
  });

  testWidgets('the totals sit at the bottom too, just above the download', (tester) async {
    await pumpCard(tester);
    final totals = tester.getTopLeft(find.text('8 trips, Tk 225 on fares')).dy;
    expect(totals, greaterThan(tester.getTopLeft(find.text('Trips')).dy));
    expect(totals, greaterThan(tester.getTopLeft(find.textContaining('Your card keeps only its last 10')).dy));
    expect(totals, lessThan(tester.getTopLeft(find.text('Download statement (PDF)')).dy));
    expect(find.text('15 Jul to 27 Sep'), findsOneWidget); // said once, not twice
  });

  testWidgets('an opened trip is tinted and unfolds gradually, then folds away', (tester) async {
    await pumpCard(tester);
    final row = find.ancestor(of: find.text('Pallabi').first, matching: find.byType(InkWell)).first;
    Color? tint() =>
        tester.widget<Material>(find.ancestor(of: row, matching: find.byType(Material)).first).color;
    final closed = tester.getSize(row).height;
    expect(tint(), Colors.white);

    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final midway = tester.getSize(row).height;
    await tester.pumpAndSettle();
    final open = tester.getSize(row).height;
    expect(midway, inExclusiveRange(closed, open));
    expect(tint(), isNot(Colors.white));

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Tk 37 before, Tk 10 after'), findsNothing);
    expect(tester.getSize(row).height, closeTo(closed, 0.5));
    expect(tint(), Colors.white);
  });
}
