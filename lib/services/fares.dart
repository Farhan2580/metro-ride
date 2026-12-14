// Fares for the Journey screen. Exact when the rider has made that trip with
// their own card; otherwise an estimate by distance until the official fare
// chart is in the app. Pure Dart, no Flutter.

import '../data/stations.dart';
import 'trip_history.dart';

class FareQuote {
  /// Single-ticket fare in taka (always a multiple of Tk 10).
  final int single;

  /// True when the fare comes from the rider's own trips (exact); false for
  /// an estimate.
  final bool fromYourTrips;

  const FareQuote(this.single, {required this.fromYourTrips});

  /// MRT Pass and Rapid Pass take 10% off.
  int get withPass => single * 9 ~/ 10;
}

/// About Tk 10 for every 1.5 stations, from Tk 20 to Tk 100. Matches 4 of the
/// 5 fares seen on a real card; the station fare chart is exact.
int estimatedFare(int stations) => (((stations * 20 / 3) / 10).round() * 10).clamp(20, 100);

/// Null for the same station or a station code the app doesn't know.
FareQuote? quoteFare(int fromCode, int toCode, List<HistoryEntry> history) {
  if (fromCode == toCode) return null;
  final stations = stationsBetween(fromCode, toCode);
  if (stations == null) return null;
  for (final e in history) {
    final single = e.singleTicketFare;
    if (e.isRecharge || e.fareIsBorrowed || single == null) continue;
    final a = e.tx.fromStation, b = e.tx.toStation;
    if ((a == fromCode && b == toCode) || (a == toCode && b == fromCode)) {
      return FareQuote(single, fromYourTrips: true);
    }
  }
  return FareQuote(estimatedFare(stations), fromYourTrips: false);
}
