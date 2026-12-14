// Journey: plan a trip on Line 6. A green ticket with the fare, the next
// trains from where you board, and the ride stop by stop.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/stations.dart';
import '../services/alert_book.dart';
import '../services/app_store.dart';
import '../services/fares.dart';
import '../services/ride.dart' show RailTrack;
import '../services/service_alerts.dart' show clockText;
import '../services/timetable.dart';
import '../services/trip_history.dart';
import '../theme.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);
const _page = Color(0xFFF4F6F3);
const _idle = Color(0xFFDDE3DF);

int? _codeOf(String name) {
  for (final e in stationCodeNames.entries) {
    if (e.value == name) return e.key;
  }
  return null;
}

final _track = RailTrack();

String _clock(double minutes) => clockText(minutes.round() % (24 * 60));

/// Everything the Journey tab shows about one trip.
class _Trip {
  final List<String> names;
  final int a, b;
  final FareQuote? quote;
  final double km;
  final double rideMin;
  final List<double> boards; // when the next trains reach the boarding station
  final bool tomorrow; // boards are tomorrow's first trains
  final String? stopped; // the metro is closed now: why
  final String? back;
  final String? warning; // a station of this trip is closed
  final double nowMin;

  _Trip._(this.names, this.a, this.b, this.quote, this.km, this.rideMin, this.boards, this.tomorrow, this.stopped,
      this.back, this.warning, this.nowMin);

  bool get south => b > a;
  int get hops => (b - a).abs();
  String get toward => south ? names.last : names.first;

  /// Stations of the trip in riding order.
  List<int> get path => [for (var k = 0; k <= hops; k++) south ? a + k : a - k];

  /// When the next train reaches station [i] of the line (on the ride).
  double? timeAt(int i) {
    if (boards.isEmpty) return null;
    return boards.first + arrivalAfter(i, south: south) - arrivalAfter(a, south: south);
  }

  factory _Trip.of(String from, String to, DateTime now, AlertBook book, List<HistoryEntry> history) {
    final names = openStations.map((s) => s.name).toList();
    final a = names.indexOf(from), b = names.indexOf(to);
    final ca = _codeOf(from), cb = _codeOf(to);
    final quote = ca == null || cb == null ? null : quoteFare(ca, cb, history);
    final km = (_track.at[b] - _track.at[a]).abs() / 1000;
    final south = b > a;
    final m = minuteOfDay(now);
    final reach = arrivalAfter(a, south: south);
    List<double> boardsOn(Timetable tt, double after) => [
          for (final d in tt.departures(south: south))
            if (d + reach >= after - 0.1) d + reach
        ].take(3).toList();

    var boards = boardsOn(Timetable.forDay(now), m);
    var tomorrow = false;
    if (boards.isEmpty) {
      boards = boardsOn(Timetable.forDay(now.add(const Duration(days: 1))), 0);
      tomorrow = true;
    }
    final closure = book.closureAt();
    final shut = book.closedStationsAt();
    String? warning;
    for (final i in [a, b]) {
      if (closure == null && shut.contains(i)) warning = '${names[i]} is closed now: trains pass without stopping.';
    }
    return _Trip._(names, a, b, quote, km, arrivalAfter(b, south: south) - reach, closure == null ? boards : const [],
        tomorrow, closure?.title, closure?.back, warning, m);
  }
}

class JourneyScreen extends StatefulWidget {
  const JourneyScreen({super.key});

  @override
  State<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends State<JourneyScreen> {
  late String _from;
  late String _to;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _from = 'Uttara North';
    _to = 'Motijheel';
    final store = AppStore.instance;
    final card = store.latest;
    if (card != null) {
      final names = openStations.map((s) => s.name).toSet();
      for (final e in store.historyFor(card.cardId)) {
        if (e.isRecharge) continue;
        final a = stationName(e.tx.fromStation), b = stationName(e.tx.toStation);
        if (names.contains(a) && names.contains(b) && a != b) {
          _from = a;
          _to = b;
        }
        break;
      }
    }
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  void _set(String from, String to) => setState(() {
        _from = from;
        _to = to;
      });

  Future<void> _pick({required bool boarding}) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _page,
      builder: (_) => _PickSheet(from: _from, to: _to, boarding: boarding),
    );
    if (picked == null) return;
    if (boarding) {
      picked == _to ? _set(_to, _from) : _set(picked, _to);
    } else {
      picked == _from ? _set(_to, _from) : _set(_from, picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    final book = AlertBook.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([store, book]),
      builder: (context, _) {
        final card = store.latest;
        final history = card == null ? const <HistoryEntry>[] : store.historyFor(card.cardId);
        final trip = _Trip.of(_from, _to, DateTime.now(), book, history);
        return _TicketView(
          trip: trip,
          onPickFrom: () => _pick(boarding: true),
          onPickTo: () => _pick(boarding: false),
          onSwap: () => _set(_to, _from),
        );
      },
    );
  }
}

class _TicketView extends StatelessWidget {
  final _Trip trip;
  final VoidCallback onPickFrom, onPickTo, onSwap;
  const _TicketView({required this.trip, required this.onPickFrom, required this.onPickTo, required this.onSwap});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        const Text('Plan a trip',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.3)),
        const SizedBox(height: 14),
        _RouteCard(
            from: trip.names[trip.a],
            to: trip.names[trip.b],
            onPickFrom: onPickFrom,
            onPickTo: onPickTo,
            onSwap: onSwap),
        if (trip.warning != null) ...[const SizedBox(height: 12), _Warning(text: trip.warning!)],
        const SizedBox(height: 14),
        _Ticket(trip: trip),
        const SizedBox(height: 22),
        _NextTrainsCard(trip: trip),
        if (trip.boards.isNotEmpty) ...[
          const SizedBox(height: 22),
          const Text('Your ride', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 4),
          Text('Stop by stop, on the ${_clock(trip.boards.first)} train',
              style: const TextStyle(fontSize: 13, color: _muted)),
          const SizedBox(height: 10),
          _RideTimeline(trip: trip),
        ],
        const SizedBox(height: 14),
        const Text('Times are worked out from the timetable, so a train can be a minute or two off.',
            style: TextStyle(fontSize: 12, color: _muted, height: 1.4)),
      ],
    );
  }
}

/// A green ticket: the fare on top, the trip below a torn edge.
class _Ticket extends StatelessWidget {
  final _Trip trip;
  const _Ticket({required this.trip});

  @override
  Widget build(BuildContext context) {
    final q = trip.quote;
    final top = Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Single ticket', style: TextStyle(color: Colors.white70, fontSize: 13))),
              if (q != null) _SourceChip(exact: q.fromYourTrips),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(q == null ? 'Tk —' : 'Tk ${q.single}',
                        key: ValueKey(q?.single),
                        style: const TextStyle(
                            color: Colors.white, fontSize: 48, fontWeight: FontWeight.w800, height: 1.05)),
                  ),
                ),
              ),
              if (q != null)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text('With MRT / Rapid Pass', style: TextStyle(color: Colors.white70, fontSize: 11)),
                          Text('Tk ${q.withPass}',
                              style: const TextStyle(color: brandAmber, fontSize: 22, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (q != null && !q.fromYourTrips) ...[
            const SizedBox(height: 6),
            const Text('Estimated from distance. The fare chart at the station has the exact fare.',
                style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.35)),
          ],
        ],
      ),
    );
    final bottom = Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stat(value: '${trip.hops}', label: trip.hops == 1 ? 'stop' : 'stops'),
              _Stat(value: trip.km.toStringAsFixed(1), label: 'km'),
              _Stat(value: '${trip.rideMin.round()}', label: 'min on the train'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(trip.south ? Icons.south_rounded : Icons.north_rounded, color: brandAmber, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    const TextSpan(text: 'Take the train towards '),
                    TextSpan(text: trip.toward, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return Container(
      decoration: BoxDecoration(color: brandGreen, borderRadius: BorderRadius.circular(22)),
      child: Column(
        children: [
          top,
          const _TornEdge(),
          bottom,
        ],
      ),
    );
  }
}

/// The ticket's perforation, with a bite out of each side.
class _TornEdge extends StatelessWidget {
  const _TornEdge();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 20,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: LayoutBuilder(builder: (context, c) {
              final n = (c.maxWidth / 10).floor();
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < n; i++)
                    Container(width: 5, height: 2, color: Colors.white.withValues(alpha: 0.28)),
                ],
              );
            }),
          ),
          const Positioned(left: -10, child: CircleAvatar(radius: 10, backgroundColor: _page)),
          const Positioned(right: -10, child: CircleAvatar(radius: 10, backgroundColor: _page)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value, label;
  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  final bool exact;
  const _SourceChip({required this.exact});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
      decoration: BoxDecoration(
        color: exact ? const Color(0x33FFFFFF) : const Color(0x33E8A33D),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(exact ? Icons.check_circle : Icons.straighten, size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Text(exact ? 'From your trips' : 'Estimate',
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// The next three trains from the boarding station, and when you arrive.
class _NextTrainsCard extends StatelessWidget {
  final _Trip trip;
  const _NextTrainsCard({required this.trip});

  @override
  Widget build(BuildContext context) {
    final from = trip.names[trip.a], to = trip.names[trip.b];
    if (trip.stopped != null) {
      return _Warning(text: 'No trains now: ${trip.stopped}.${trip.back == null ? '' : ' Trains back ${trip.back}.'}');
    }
    final first = trip.boards.first;
    final wait = first - trip.nowMin;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _mist)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(trip.tomorrow ? 'No more trains today. Tomorrow from $from' : 'Next trains from $from',
              style: const TextStyle(fontSize: 13, color: _muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < trip.boards.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                    decoration: BoxDecoration(
                      color: i == 0 ? const Color(0xFFE3F1EC) : _page,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: i == 0 ? brandGreen.withValues(alpha: 0.35) : _idle),
                    ),
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_clock(trip.boards[i]),
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w600,
                                  color: i == 0 ? brandGreen : _ink)),
                        ),
                        if (i == 0 && !trip.tomorrow && wait < 60)
                          Text(wait < 1 ? 'now' : 'in ${wait.round()} min',
                              style: const TextStyle(fontSize: 12, color: brandGreen, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.flag_rounded, size: 18, color: brandAmber),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: 'Reach $to about '),
                      TextSpan(
                          text: _clock(first + trip.rideMin),
                          style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
                    ]),
                    style: const TextStyle(fontSize: 14, color: _muted)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Every stop of the ride, with the time the train gets there.
class _RideTimeline extends StatelessWidget {
  final _Trip trip;
  const _RideTimeline({required this.trip});

  @override
  Widget build(BuildContext context) {
    final path = trip.path;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _mist)),
      child: Column(
        children: [
          for (var k = 0; k < path.length; k++)
            _TimelineRow(
              name: trip.names[path[k]],
              time: _clock(trip.timeAt(path[k])!),
              first: k == 0,
              last: k == path.length - 1,
            ),
        ],
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final String name, time;
  final bool first, last;
  const _TimelineRow({required this.name, required this.time, required this.first, required this.last});

  @override
  Widget build(BuildContext context) {
    final end = first || last;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: end ? 52 : 38),
      child: IntrinsicHeight(
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Column(
                    children: [
                      Expanded(child: Container(width: 4, color: first ? Colors.transparent : brandGreen)),
                      Expanded(child: Container(width: 4, color: last ? Colors.transparent : brandGreen)),
                    ],
                  ),
                  Container(
                    width: end ? 18 : 10,
                    height: end ? 18 : 10,
                    decoration: BoxDecoration(
                      color: last ? brandAmber : (first ? brandGreen : Colors.white),
                      shape: BoxShape.circle,
                      border: Border.all(color: end ? Colors.white : brandGreen, width: end ? 3 : 2.5),
                      boxShadow: end
                          ? [
                              BoxShadow(
                                  color: (last ? brandAmber : brandGreen).withValues(alpha: 0.35), spreadRadius: 2)
                            ]
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: TextStyle(
                            fontSize: end ? 16 : 14,
                            fontWeight: end ? FontWeight.w800 : FontWeight.w500,
                            color: end ? _ink : _muted)),
                    if (end)
                      Text(first ? 'Board here' : 'Get off here',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: first ? brandGreen : const Color(0xFF8A5A00))),
                  ],
                ),
              ),
            ),
            Text(time,
                style: TextStyle(
                    fontSize: end ? 15 : 13,
                    fontWeight: end ? FontWeight.w800 : FontWeight.w500,
                    color: end ? _ink : _muted,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      ),
    );
  }
}

class _Warning extends StatelessWidget {
  final String text;
  const _Warning({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF1D49A)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFF8A5A00), size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF5C3D00), height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  final String from, to;
  final VoidCallback onPickFrom, onPickTo, onSwap;
  const _RouteCard(
      {required this.from, required this.to, required this.onPickFrom, required this.onPickTo, required this.onSwap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _mist)),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Stack(
              children: [
                const Positioned(
                    left: 23, top: 43, bottom: 43, child: SizedBox(width: 3, child: ColoredBox(color: brandGreen))),
                Column(
                  children: [
                    _Field(
                        key: const ValueKey('route-from'),
                        label: 'From',
                        value: from,
                        dot: brandGreen,
                        onTap: onPickFrom),
                    const Divider(height: 1, indent: 52, endIndent: 8, color: _mist),
                    _Field(key: const ValueKey('route-to'), label: 'To', value: to, dot: brandAmber, onTap: onPickTo),
                  ],
                ),
              ],
            ),
          ),
          IconButton.filledTonal(tooltip: 'Swap stations', onPressed: onSwap, icon: const Icon(Icons.swap_vert)),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label, value;
  final Color dot;
  final VoidCallback onTap;
  const _Field({super.key, required this.label, required this.value, required this.dot, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Row(
          children: [
            const SizedBox(width: 16),
            Container(
              width: 17,
              height: 17,
              decoration: BoxDecoration(
                color: dot,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [BoxShadow(color: dot.withValues(alpha: 0.35), spreadRadius: 2)],
              ),
            ),
            const SizedBox(width: 19),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
                    const SizedBox(height: 2),
                    Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _ink)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickSheet extends StatelessWidget {
  final String from, to;
  final bool boarding;
  const _PickSheet({required this.from, required this.to, required this.boarding});

  @override
  Widget build(BuildContext context) {
    final names = openStations.map((s) => s.name).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(boarding ? 'Where do you board?' : 'Where do you get off?',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _ink)),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final n in names)
                  ListTile(
                    title:
                        Text(n, style: TextStyle(fontWeight: n == from || n == to ? FontWeight.w800 : FontWeight.w500)),
                    trailing: n == from
                        ? const Text('From', style: TextStyle(color: brandGreen, fontWeight: FontWeight.w700))
                        : n == to
                            ? const Text('To', style: TextStyle(color: Color(0xFF8A5A00), fontWeight: FontWeight.w700))
                            : null,
                    onTap: () => Navigator.of(context).pop(n),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
