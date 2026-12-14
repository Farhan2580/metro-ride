import 'dart:async';
import 'dart:convert';

import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metro_sathi/models.dart';
import 'package:metro_sathi/services/app_store.dart';
import 'package:metro_sathi/services/balance_widget.dart';
import 'package:metro_sathi/services/felica_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/sample_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = AppStore.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.load();
  });

  test('keeps records from earlier scans', () async {
    await store.addReading(sampleReading(records: sampleRecords().sublist(3), readAt: DateTime(2026, 8, 13, 15)));
    await store.addReading(sampleReading());
    expect(store.historyFor(sampleCardId).length, 10);
  });

  test('trip log survives a restart', () async {
    await store.addReading(sampleReading());
    await store.load();
    expect(store.historyFor(sampleCardId).length, 10);
  });

  test('builds the log from scans saved before the update, real cards only', () async {
    // Review Focus 4
    SharedPreferences.setMockInitialValues({
      'readings': [jsonEncode(FelicaReader.demoCard().toJson()), jsonEncode(sampleReading().toJson())],
    });
    await store.load();
    expect(store.historyFor(sampleCardId).length, 10);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('trip_log_$sampleCardId'), isTrue);
    expect(prefs.containsKey('trip_log_DEMO000000004821'), isFalse);
  });

  test('keeps each card separate', () async {
    // Review Focus 2
    await store.addReading(sampleReading());
    await store.addReading(CardReading(
      cardId: 'FEDCBA9876543210',
      readAt: DateTime(2026, 12, 6),
      balance: 50,
      transactions: [syntheticRecord(counter: 7, balance: 50)],
    ));
    expect(store.historyFor(sampleCardId).length, 10);
    expect(store.historyFor('FEDCBA9876543210').length, 1);
  });

  test('caps the log at 5000 records', () async {
    await store.addReading(sampleReading(records: [for (var c = 6000; c > 0; c--) syntheticRecord(counter: c)]));
    final h = store.historyFor(sampleCardId);
    expect(h.length, 5000);
    expect(h.first.tx.counter, 6000);
  });

  test('demo card has no saved log', () async {
    await store.useDemoCard();
    expect(store.historyFor('DEMO000000004821').length, 3);
    expect((await SharedPreferences.getInstance()).containsKey('trip_log_DEMO000000004821'), isFalse);
  });

  test('lost card record lists trips', () async {
    await store.addReading(sampleReading());
    final t = store.lostCardRecord();
    expect(t, contains('27 Sep 2026, 2 PM  Pallabi to Agargaon  fare Tk 27  balance Tk 10'));
    expect(t, contains('12 Aug 2026, 3 PM  Recharge at Uttara Center  added Tk 100  balance Tk 113'));
    expect(t, contains('15 Jul 2026, 8 PM  Uttara South to Kazipara  fare about Tk 27  balance Tk 58'));
  });

  test('cancel ends a read the reader never answers', () async {
    final pending = Completer<CardReading>();
    var stops = 0;
    store.readCard = () => pending.future;
    store.stopReader = () async => stops++;
    addTearDown(() {
      store.readCard = FelicaReader.readCard;
      store.stopReader = () => FlutterNfcKit.finish();
    });
    final scan = store.scanCard();
    expect(store.busy, isTrue);
    await store.cancelScan();
    expect(store.busy, isFalse);
    expect(stops, 1);
    expect(await scan, isFalse);
    // The cancelled read answers late: nothing is saved.
    pending.complete(sampleReading());
    await Future<void>.delayed(Duration.zero);
    expect(store.readings, isEmpty);
  });

  test('balance lasts: riding days left, from the trips you take', () async {
    // The sample card's 8 trips cost Tk 225 over 6 riding days: Tk 37.5 a day.
    await store.addReading(sampleReading());
    expect(store.daysLeftFromTrips(), closeTo(10 / 37.5, 1e-9));
    expect(store.ridingDaysLeft(), closeTo(10 / 37.5, 1e-9));
  });

  test('balance lasts: nothing to go on without trips', () async {
    await store.addReading(sampleReading(records: const []));
    expect(store.daysLeftFromTrips(), isNull);
    expect(store.ridingDayCost(), isNull);
    expect(store.ridingDaysFor(500), isNull);
  });

  test('a riding day costs what the rider spends on one, so Tk 500 lasts about 13 days', () async {
    await store.addReading(sampleReading());
    expect(store.ridingDayCost(), closeTo(37.5, 1e-9));
    expect(store.ridingDaysFor(500), closeTo(500 / 37.5, 1e-9));
  });

  test('a backup brings every trip back, and restoring twice adds nothing', () async {
    await store.addReading(sampleReading());
    final saved = store.backupJson();
    SharedPreferences.setMockInitialValues({});
    await store.load();
    expect(store.latest, isNull);
    expect(await store.restoreBackup(saved), 10);
    expect(store.historyFor(sampleCardId).length, 10);
    expect(await store.restoreBackup(saved), 0);
    expect(store.readings.length, 1);
    await store.load(); // and it was saved
    expect(store.historyFor(sampleCardId).length, 10);
  });

  test('a backup keeps the money waiting at an AVM, and restoring brings it back', () async {
    await store.addReading(sampleReading());
    await store.setPendingRecharge(100);
    final saved = store.backupJson();
    SharedPreferences.setMockInitialValues({});
    await store.load();
    expect(store.pendingRecharge, 0);
    await store.restoreBackup(saved);
    expect(store.pendingRecharge, 100);
    await store.load(); // and it was saved
    expect(store.pendingRecharge, 100);
  });

  test('restoring keeps money already waiting on this phone', () async {
    await store.addReading(sampleReading());
    await store.setPendingRecharge(100);
    final saved = store.backupJson();
    await store.setPendingRecharge(500);
    await store.restoreBackup(saved);
    expect(store.pendingRecharge, 500);
  });

  test('a backup from before it kept the waiting money leaves it as it is', () async {
    await store.addReading(sampleReading());
    final old = jsonDecode(store.backupJson()) as Map<String, dynamic>..remove('pendingRecharge');
    await store.setPendingRecharge(200);
    await store.restoreBackup(jsonEncode(old));
    expect(store.pendingRecharge, 200);
  });

  test('a file that is not a backup is refused', () async {
    expect(() => store.restoreBackup('{"hello": 1}'), throwsFormatException);
  });

  test('a scan refreshes the home-screen widget', () async {
    final pushed = <String>[];
    store.updateWidget = (r) async => pushed.add('${r.shortId} ${r.balance}');
    addTearDown(() => store.updateWidget = BalanceWidget.update);
    await store.addReading(sampleReading());
    expect(pushed, ['CDEF 10']);
  });
}
