// Turns card records into one trip history: merges every scan into a log
// that grows past the card's own 10 records, and works out fares, recharges
// and a summary. Pure Dart, no Flutter.

import '../data/stations.dart';
import '../models.dart';

/// Merges [incoming] (a new scan, newest first) into [log] (newest first).
/// A record is the same record when its 16 bytes are the same.
List<CardTransaction> mergeRecords(List<CardTransaction> log, List<CardTransaction> incoming) {
  final seen = <String>{};
  final merged = <CardTransaction>[
    for (final t in [...incoming, ...log])
      if (seen.add(t.rawHex)) t,
  ];
  if (merged.every((t) => t.counter != null)) {
    merged.sort((a, b) => b.counter!.compareTo(a.counter!));
  }
  return merged;
}

class HistoryEntry {
  final CardTransaction tx;

  /// Balance change from the record before it: + recharge, - trip. Null for
  /// the oldest record, or when records are missing in between.
  final int? change;

  /// For a trip whose change is unknown: the fare of another trip on the same
  /// route (fares are the same in both directions).
  final int? borrowedFare;

  const HistoryEntry(this.tx, this.change, this.borrowedFare);

  DateTime? get when => tx.time;
  bool get isRecharge => tx.isRecharge;
  int? get fare => isRecharge ? null : (change != null ? -change! : borrowedFare);
  bool get fareIsBorrowed => !isRecharge && change == null && borrowedFare != null;
  int? get rechargeAmount => isRecharge ? change : null;
  int? get balanceBefore => change == null ? null : tx.balanceAfter - change!;

  /// MRT and Rapid Pass take 10% off the single-ticket fare, which is always
  /// a multiple of Tk 10. Null when the paid fare doesn't fit that.
  int? get singleTicketFare {
    final f = fare;
    if (f == null || (f * 10) % 9 != 0) return null;
    final single = f * 10 ~/ 9;
    return single % 10 == 0 ? single : null;
  }
}

String _routeKey(CardTransaction t) =>
    t.fromStation < t.toStation ? '${t.fromStation}-${t.toStation}' : '${t.toStation}-${t.fromStation}';

/// Records next to each other on the card: the event counter moves by 2 for
/// a trip (tap in, tap out) and 1 for a recharge. No counter counts as next.
bool _adjacent(CardTransaction newer, CardTransaction older) {
  final n = newer.counter, o = older.counter;
  if (n == null || o == null) return true;
  return n - o == (newer.isRecharge ? 1 : 2);
}

/// [log] is newest first; so is the result.
List<HistoryEntry> buildHistory(List<CardTransaction> log) {
  final changes = [
    for (var i = 0; i < log.length; i++)
      i + 1 < log.length && _adjacent(log[i], log[i + 1]) ? log[i].balanceAfter - log[i + 1].balanceAfter : null,
  ];
  final knownFares = <String, int>{};
  for (var i = 0; i < log.length; i++) {
    final c = changes[i];
    if (!log[i].isRecharge && c != null && c < 0) knownFares.putIfAbsent(_routeKey(log[i]), () => -c);
  }
  return [
    for (var i = 0; i < log.length; i++)
      HistoryEntry(
        log[i],
        changes[i],
        changes[i] == null && !log[i].isRecharge ? knownFares[_routeKey(log[i])] : null,
      ),
  ];
}

class HistorySummary {
  final int trips;
  final int fares;
  final int recharged;
  final int saved;
  final DateTime? from;
  final DateTime? to;
  final String? topRoute;
  final int topRouteTrips;

  const HistorySummary({
    required this.trips,
    required this.fares,
    required this.recharged,
    required this.saved,
    required this.from,
    required this.to,
    required this.topRoute,
    required this.topRouteTrips,
  });

  factory HistorySummary.of(List<HistoryEntry> entries) {
    var trips = 0, fares = 0, recharged = 0, saved = 0;
    DateTime? from, to;
    final routeTrips = <String, int>{};
    final routeNames = <String, String>{};
    for (final e in entries) {
      final w = e.when;
      if (w != null) {
        if (from == null || w.isBefore(from)) from = w;
        if (to == null || w.isAfter(to)) to = w;
      }
      if (e.isRecharge) {
        recharged += e.rechargeAmount ?? 0;
        continue;
      }
      trips++;
      fares += e.fare ?? 0;
      final single = e.singleTicketFare;
      if (single != null) saved += single - e.fare!;
      final key = _routeKey(e.tx);
      routeTrips[key] = (routeTrips[key] ?? 0) + 1;
      final hi = e.tx.fromStation > e.tx.toStation ? e.tx.fromStation : e.tx.toStation;
      final lo = e.tx.fromStation > e.tx.toStation ? e.tx.toStation : e.tx.fromStation;
      // An en dash, not "↔": Samsung phones draw that arrow as a blue emoji.
      routeNames[key] = '${stationName(hi)} – ${stationName(lo)}';
    }
    String? top;
    var topTrips = 0;
    routeTrips.forEach((key, n) {
      if (n > topTrips) {
        top = key;
        topTrips = n;
      }
    });
    return HistorySummary(
      trips: trips,
      fares: fares,
      recharged: recharged,
      saved: saved,
      from: from,
      to: to,
      topRoute: topTrips >= 2 ? routeNames[top] : null,
      topRouteTrips: topTrips,
    );
  }
}
