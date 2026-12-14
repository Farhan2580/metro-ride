// The metro service alerts this phone knows about, kept in
// shared_preferences: what's on now, what's coming, and what ended this
// week. Pushes arrive here from Firebase (also from its background isolate,
// hence reload), and Home, Notices, Live and Journey read from here.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/stations.dart';
import 'service_alerts.dart';

class AlertBook extends ChangeNotifier {
  AlertBook();
  static final instance = AlertBook();

  static const _alertsKey = 'service_alerts';
  static const _seenKey = 'service_alerts_seen';
  static const _onKey = 'service_alerts_on';

  /// How long an ended alert stays under "Earlier".
  static const keepFor = Duration(days: 7);

  /// How far ahead an announced alert counts as coming up.
  static const ahead = Duration(hours: 48);

  /// The time the screens ask about (tests set it).
  DateTime Function() clock = DateTime.now;

  final List<ServiceAlert> _alerts = [];
  final Set<String> _seen = {};

  /// Every pushed alert kept on the phone, ended ones included.
  List<ServiceAlert> get alerts => List.unmodifiable(_alerts);
  bool enabled = true;

  Future<void> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    _alerts
      ..clear()
      ..addAll([
        for (final s in prefs.getStringList(_alertsKey) ?? const <String>[])
          if (_decode(s) case final a?) a,
      ]);
    _seen
      ..clear()
      ..addAll(prefs.getStringList(_seenKey) ?? const []);
    enabled = prefs.getBool(_onKey) ?? true;
    if (_prune(now ?? clock())) await _save(prefs);
    notifyListeners();
  }

  /// Picks up what another isolate (Firebase's background handler) saved.
  Future<void> reload({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await load(now: now);
  }

  /// Keeps [a]; false if it was already here. "Running again" ends every
  /// alert that is on at that moment (not ones announced for later).
  Future<bool> add(ServiceAlert a, {DateTime? now}) async {
    final t = now ?? clock();
    if (_alerts.any((x) => x.id == a.id)) return false;
    if (a.kind == AlertKind.normal) {
      for (var i = 0; i < _alerts.length; i++) {
        if (_alerts[i].coversAt(t)) _alerts[i] = _alerts[i].endingAt(t.subtract(const Duration(milliseconds: 1)));
      }
    }
    _alerts.add(a);
    _prune(t);
    await _save(await SharedPreferences.getInstance());
    notifyListeners();
    return true;
  }

  /// On now, or starting within [ahead]; the Friday note included. Soonest first.
  List<ServiceAlert> current([DateTime? now]) {
    final t = now ?? clock();
    final friday = fridayAlert(t);
    return [
      if (friday != null) friday,
      for (final a in _alerts)
        if (a.coversAt(t) || (a.from.isAfter(t) && a.from.isBefore(t.add(ahead)))) a,
    ]..sort((a, b) => a.from.compareTo(b.from));
  }

  /// Ended within [keepFor], latest first.
  List<ServiceAlert> earlier([DateTime? now]) {
    final t = now ?? clock();
    return [
      for (final a in _alerts)
        if (a.until.isBefore(t)) a,
    ]..sort((a, b) => b.until.compareTo(a.until));
  }

  /// The closure that is on now, if any.
  ServiceAlert? closureAt([DateTime? now]) {
    final t = now ?? clock();
    for (final a in _alerts) {
      if (a.stopsTrains && a.coversAt(t)) return a;
    }
    return null;
  }

  /// Stations a rider can't use now: all of them during a closure.
  Set<int> closedStationsAt([DateTime? now]) {
    final t = now ?? clock();
    if (closureAt(t) != null) return {for (var i = 0; i < openStations.length; i++) i};
    return {
      for (final a in _alerts)
        if (a.kind == AlertKind.stations && a.coversAt(t)) ...a.stations,
    };
  }

  /// A pushed alert on now or coming up that Notices hasn't shown yet.
  bool unseen([DateTime? now]) => current(now).any((a) => !a.builtIn && !_seen.contains(a.id));

  Future<void> markSeen([DateTime? now]) async {
    final before = _seen.length;
    _seen.addAll([for (final a in current(now)) if (!a.builtIn) a.id]);
    if (_seen.length == before) return;
    await _save(await SharedPreferences.getInstance());
    notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    enabled = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onKey, on);
    notifyListeners();
  }

  /// Drops alerts that ended more than [keepFor] ago; true if any went.
  bool _prune(DateTime now) {
    final n = _alerts.length;
    _alerts.removeWhere((a) => a.until.isBefore(now.subtract(keepFor)));
    _seen.removeWhere((id) => !_alerts.any((a) => a.id == id));
    return _alerts.length != n;
  }

  Future<void> _save(SharedPreferences prefs) async {
    await prefs.setStringList(_alertsKey, [for (final a in _alerts) jsonEncode(a.toJson())]);
    await prefs.setStringList(_seenKey, _seen.toList());
  }

  static ServiceAlert? _decode(String s) {
    try {
      return ServiceAlert.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null; // a damaged entry is skipped, not fatal
    }
  }
}
