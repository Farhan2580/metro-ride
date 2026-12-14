// Holds the app's data, saves it on the phone, and tells screens to refresh.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/stations.dart';
import '../models.dart';
import 'balance_widget.dart';
import 'date_text.dart';
import 'felica_reader.dart';
import 'trip_history.dart';

class AppStore extends ChangeNotifier {
  AppStore._();
  static final AppStore instance = AppStore._();

  static const _readingsKey = 'readings';
  static const _pendingKey = 'pending_recharge';
  static const _alertDaysKey = 'alert_days';
  static const _alertOnKey = 'alert_on';
  static const _maxReadings = 300;
  static const _tripLogPrefix = 'trip_log_';
  static const _maxLogRecords = 5000;

  final List<CardReading> readings = []; // oldest first

  /// Every record seen for each real card, newest first. The card keeps only
  /// its last 10, so each scan adds what's new and the older ones stay here.
  final Map<String, List<CardTransaction>> _tripLogs = {};
  int pendingRecharge = 0; // taka paid online but not yet loaded at an AVM
  int alertDays = 2; // warn when the balance lasts fewer days than this
  bool alertOn = true;
  bool busy = false;
  String? lastError;

  CardReading? get latest => readings.isEmpty ? null : readings.last;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_readingsKey) ?? [];
    readings
      ..clear()
      ..addAll(raw.map((s) => CardReading.fromJson(jsonDecode(s) as Map<String, dynamic>)));
    pendingRecharge = prefs.getInt(_pendingKey) ?? 0;
    alertDays = prefs.getInt(_alertDaysKey) ?? 2;
    alertOn = prefs.getBool(_alertOnKey) ?? true;

    _tripLogs.clear();
    for (final id in {for (final r in readings) if (!r.isDemo) r.cardId}) {
      final saved = prefs.getStringList('$_tripLogPrefix$id');
      if (saved != null) {
        _tripLogs[id] = [
          for (final s in saved) CardTransaction.fromJson(jsonDecode(s) as Map<String, dynamic>),
        ];
      } else {
        // Scans saved before the trip log existed: build the log from them.
        var log = <CardTransaction>[];
        for (final r in readingsFor(id)) {
          log = mergeRecords(log, r.transactions);
        }
        _tripLogs[id] = _capped(log);
        await _saveLog(prefs, id);
      }
    }
    notifyListeners();
  }

  static List<CardTransaction> _capped(List<CardTransaction> log) =>
      log.length > _maxLogRecords ? log.sublist(0, _maxLogRecords) : log;

  Future<void> _saveLog(SharedPreferences prefs, String cardId) => prefs.setStringList(
        '$_tripLogPrefix$cardId',
        [for (final t in _tripLogs[cardId] ?? const <CardTransaction>[]) jsonEncode(t.toJson())],
      );

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        _readingsKey, readings.map((r) => jsonEncode(r.toJson())).toList());
    await prefs.setInt(_pendingKey, pendingRecharge);
    await prefs.setInt(_alertDaysKey, alertDays);
    await prefs.setBool(_alertOnKey, alertOn);
  }

  /// How a card is read and how the reader is stopped; tests swap in fakes.
  @visibleForTesting
  Future<CardReading> Function() readCard = FelicaReader.readCard;
  @visibleForTesting
  Future<void> Function() stopReader = () => FlutterNfcKit.finish();

  Completer<CardReading?>? _cancel;

  /// Reads the real card. Returns true on success, false on failure or cancel.
  Future<bool> scanCard() async {
    final cancel = _cancel = Completer<CardReading?>();
    busy = true;
    lastError = null;
    notifyListeners();
    try {
      // The NFC plugin's finish() never answers a pending poll, so a cancel
      // has to end the wait here; a late answer from that read is ignored.
      final reading = await Future.any<CardReading?>([readCard(), cancel.future]);
      if (reading == null) return false;
      await addReading(reading);
      return true;
    } catch (e) {
      if (!cancel.isCompleted) lastError = e.toString();
      return false;
    } finally {
      if (identical(_cancel, cancel)) {
        _cancel = null;
        busy = false;
        notifyListeners();
      }
    }
  }

  /// Stops a read in progress at once (the rider pressed Cancel).
  Future<void> cancelScan() async {
    final cancel = _cancel;
    if (cancel == null) return;
    _cancel = null;
    if (!cancel.isCompleted) cancel.complete(null);
    busy = false;
    notifyListeners();
    try {
      await stopReader();
    } catch (_) {
      // The reader may already be off; nothing to undo.
    }
  }

  /// Adds a demo reading; each tap spends a little so the forecast moves.
  Future<void> useDemoCard() async {
    final prev = latest;
    final balance = (prev != null && prev.isDemo) ? (prev.balance - 50).clamp(0, 99999) : 340;
    final demo = FelicaReader.demoCard(balance: balance);
    // Pretend the previous demo scan happened a day earlier.
    final shifted = CardReading(
      cardId: demo.cardId,
      readAt: prev != null && prev.isDemo
          ? prev.readAt.add(const Duration(days: 1))
          : DateTime.now(),
      balance: demo.balance,
      transactions: demo.transactions,
      isDemo: true,
    );
    await addReading(shifted);
    notifyListeners();
  }

  /// Saves a scan, and for a real card merges its records into the trip log.
  @visibleForTesting
  Future<void> addReading(CardReading r) async {
    final prev = readingsFor(r.cardId);
    // If the balance went up by at least the pending amount, the AVM tap worked.
    if (pendingRecharge > 0 && prev.isNotEmpty) {
      if (r.balance - prev.last.balance >= pendingRecharge) pendingRecharge = 0;
    }
    readings.add(r);
    if (readings.length > _maxReadings) readings.removeAt(0);
    await _save();
    if (!r.isDemo) {
      _tripLogs[r.cardId] = _capped(mergeRecords(_tripLogs[r.cardId] ?? const [], r.transactions));
      await _saveLog(await SharedPreferences.getInstance(), r.cardId);
    }
    notifyListeners();
    // Refresh the home-screen widget in the background: the scan shouldn't
    // wait on it, and with no widget support there's nothing to do.
    try {
      unawaited(updateWidget(r).catchError((Object _) {}));
    } catch (_) {}
  }

  /// Refreshes the home-screen widget after a scan; tests swap in a fake.
  @visibleForTesting
  Future<void> Function(CardReading r) updateWidget = BalanceWidget.update;

  List<CardReading> readingsFor(String cardId) =>
      readings.where((r) => r.cardId == cardId).toList();

  /// Trips and recharges for a card, newest first. A demo card has no log;
  /// its history is its own latest records.
  List<HistoryEntry> historyFor(String cardId) {
    final list = readingsFor(cardId);
    if (list.isNotEmpty && list.last.isDemo) return buildHistory(list.last.transactions);
    return buildHistory(_tripLogs[cardId] ?? const []);
  }

  /// Average taka spent per day, from balance drops between your scans.
  /// Needs scans at least one day apart; returns null until then.
  double? averageDailySpend() {
    final current = latest;
    if (current == null) return null;
    final list = readingsFor(current.cardId);
    if (list.length < 2) return null;
    final cutoff = current.readAt.subtract(const Duration(days: 14));
    final recent = list.where((r) => r.readAt.isAfter(cutoff)).toList();
    if (recent.length < 2) return null;
    final days = recent.last.readAt.difference(recent.first.readAt).inHours / 24.0;
    if (days < 1) return null;
    var spent = 0;
    for (var i = 1; i < recent.length; i++) {
      final drop = recent[i - 1].balance - recent[i].balance;
      if (drop > 0) spent += drop; // ignore recharges
    }
    if (spent == 0) return null;
    return spent / days;
  }

  /// How many days the current balance should last, or null if unknown.
  double? daysLeft() {
    final avg = averageDailySpend();
    final current = latest;
    if (avg == null || current == null || avg <= 0) return null;
    return current.balance / avg;
  }

  /// Riding days the balance covers, from the trips themselves: what an
  /// average riding day costs over the last 30 days with trips. Null without
  /// fares to go on.
  double? daysLeftFromTrips() {
    final current = latest;
    return current == null ? null : ridingDaysFor(current.balance);
  }

  /// How many riding days [taka] pays for, at [ridingDayCost]; null without
  /// trips to go on.
  double? ridingDaysFor(int taka) {
    final cost = ridingDayCost();
    return cost == null ? null : taka / cost;
  }

  /// What an average riding day costs, over the last 30 days with trips on
  /// the card last read. Null without fares to go on.
  double? ridingDayCost() {
    final current = latest;
    if (current == null) return null;
    final perDay = <DateTime, int>{};
    for (final e in historyFor(current.cardId)) {
      final w = e.when, fare = e.fare;
      if (e.isRecharge || w == null || fare == null) continue;
      final day = DateTime(w.year, w.month, w.day);
      perDay[day] = (perDay[day] ?? 0) + fare;
    }
    if (perDay.isEmpty) return null;
    final days = perDay.keys.toList()..sort((a, b) => b.compareTo(a));
    final recent = days.take(30);
    final spent = recent.fold<int>(0, (sum, d) => sum + perDay[d]!);
    if (spent <= 0) return null;
    return spent / recent.length;
  }

  /// Everything worth keeping, as JSON: the scans, each card's trip log, and
  /// money paid online that is still waiting at an AVM.
  String backupJson() => jsonEncode({
        'app': 'metro_sathi',
        'version': 1,
        'made': DateTime.now().toIso8601String(),
        'readings': [for (final r in readings) r.toJson()],
        'tripLogs': {
          for (final e in _tripLogs.entries) e.key: [for (final t in e.value) t.toJson()],
        },
        'pendingRecharge': pendingRecharge,
      });

  /// Merges a backup into what's here. Returns how many trip records were
  /// new. Throws FormatException for a file that isn't a Dhaka Metro Ride backup.
  Future<int> restoreBackup(String json) async {
    final Object? data;
    try {
      data = jsonDecode(json);
    } on FormatException {
      throw const FormatException('This file is not a Dhaka Metro Ride backup.');
    }
    if (data is! Map<String, dynamic> || data['app'] != 'metro_sathi' || data['readings'] is! List) {
      throw const FormatException('This file is not a Dhaka Metro Ride backup.');
    }
    final have = {for (final r in readings) '${r.cardId}|${r.readAt.toIso8601String()}'};
    for (final j in data['readings'] as List) {
      final r = CardReading.fromJson(j as Map<String, dynamic>);
      if (have.add('${r.cardId}|${r.readAt.toIso8601String()}')) readings.add(r);
    }
    readings.sort((a, b) => a.readAt.compareTo(b.readAt));
    while (readings.length > _maxReadings) {
      readings.removeAt(0);
    }
    var added = 0;
    final prefs = await SharedPreferences.getInstance();
    final logs = (data['tripLogs'] as Map<String, dynamic>?) ?? const {};
    for (final e in logs.entries) {
      final before = _tripLogs[e.key]?.length ?? 0;
      final incoming = [for (final t in e.value as List) CardTransaction.fromJson(t as Map<String, dynamic>)];
      _tripLogs[e.key] = _capped(mergeRecords(_tripLogs[e.key] ?? const [], incoming));
      added += _tripLogs[e.key]!.length - before;
      await _saveLog(prefs, e.key);
    }
    // Money waiting at an AVM comes back too, unless some is already waiting
    // on this phone (that one is newer). Older backups don't have it.
    final waiting = data['pendingRecharge'];
    if (pendingRecharge == 0 && waiting is int && waiting > 0) pendingRecharge = waiting;
    await _save();
    notifyListeners();
    return added;
  }

  /// The best answer to "how long will my balance last": from trips when
  /// there are any, otherwise from balance changes between scans.
  double? ridingDaysLeft() => daysLeftFromTrips() ?? daysLeft();

  bool get shouldWarnLowBalance {
    final d = ridingDaysLeft();
    return alertOn && d != null && d < alertDays;
  }

  Future<void> setPendingRecharge(int amount) async {
    pendingRecharge = amount;
    await _save();
    notifyListeners();
  }

  Future<void> setAlert({bool? on, int? days}) async {
    if (on != null) alertOn = on;
    if (days != null) alertDays = days;
    await _save();
    notifyListeners();
  }

  /// Text you can copy and keep as proof if the card is lost.
  String lostCardRecord() {
    final current = latest;
    if (current == null) return 'No card read yet.';
    final list = readingsFor(current.cardId);
    final b = StringBuffer()
      ..writeln('Metro card record (saved by Dhaka Metro Ride)')
      ..writeln('Card ID: ${current.cardId}')
      ..writeln('Last balance: Tk ${current.balance}')
      ..writeln('Last read: ${current.readAt}')
      ..writeln('Scans saved: ${list.length}')
      ..writeln('')
      ..writeln('Recent balances:');
    for (final r in list.reversed.take(10)) {
      b.writeln('${r.readAt}  Tk ${r.balance}');
    }
    b
      ..writeln('')
      ..writeln('Trips and recharges (newest first):');
    for (final e in historyFor(current.cardId)) {
      final w = e.when;
      final when = w == null ? 'Date not on card' : '${shortDate(w, alwaysYear: true)}, ${hourLabel(w)}';
      final tx = e.tx;
      if (e.isRecharge) {
        final added = e.rechargeAmount == null ? '' : '  added Tk ${e.rechargeAmount}';
        b.writeln('$when  Recharge at ${stationName(tx.fromStation)}$added  balance Tk ${tx.balanceAfter}');
      } else {
        final fare = e.fare == null ? '' : '  fare ${e.fareIsBorrowed ? 'about ' : ''}Tk ${e.fare}';
        b.writeln('$when  ${stationName(tx.fromStation)} to ${stationName(tx.toStation)}$fare'
            '  balance Tk ${tx.balanceAfter}');
      }
    }
    return b.toString();
  }
}
