// Plan a trip: pick where you board and where you get off on Line 6, see the
// fare (exact from your own trips, otherwise an estimate), where the trip sits
// on the line, and how to get on from the station you get off at.

import 'package:material_ui/material_ui.dart';

import '../data/stations.dart';
import '../services/alert_book.dart';
import '../services/app_store.dart';
import '../services/fares.dart';
import '../services/links.dart';
import '../services/trip_history.dart';
import '../theme.dart';
import '../widgets/motion.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);

/// Card station code for a station name, or null if the card code is unknown.
int? _codeOf(String name) {
  for (final e in stationCodeNames.entries) {
    if (e.value == name) return e.key;
  }
  return null;
}

class JourneyScreen extends StatefulWidget {
  const JourneyScreen({super.key});

  @override
  State<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends State<JourneyScreen> {
  late String _from;
  late String _to;

  @override
  void initState() {
    super.initState();
    // Start on the rider's last trip, so their own exact fare shows first.
    _from = 'Uttara North';
    _to = 'Motijheel';
    final store = AppStore.instance;
    final card = store.latest;
    if (card == null) return;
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

  /// What a metro service alert means for this trip right now, if anything.
  String? _alertWarning(AlertBook book) {
    final closure = book.closureAt();
    if (closure != null) return 'The metro is closed now: ${closure.title}.';
    final shut = book.closedStationsAt();
    final names = openStations.map((s) => s.name).toList();
    for (final name in [_from, _to]) {
      if (shut.contains(names.indexOf(name))) return '$name is closed now: trains pass without stopping.';
    }
    return null;
  }

  void _set(String from, String to) => setState(() {
        _from = from;
        _to = to;
      });

  /// Opens the line as a picker. Picking the other end's station swaps them.
  Future<void> _pick({required bool boarding}) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFFF4F6F3),
      builder: (_) =>
          _LinePickerSheet(from: _from, to: _to, boarding: boarding),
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
        final warning = _alertWarning(book);
        final card = store.latest;
        final history = card == null
            ? const <HistoryEntry>[]
            : store.historyFor(card.cardId);
        final a = _codeOf(_from), b = _codeOf(_to);
        final quote = a == null || b == null ? null : quoteFare(a, b, history);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            const Text('Plan a trip',
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                    letterSpacing: -0.3)),
            const SizedBox(height: 16),
            Reveal(
              once: 'journey-route',
              order: 0,
              child: _RouteCard(
                from: _from,
                to: _to,
                onPickFrom: () => _pick(boarding: true),
                onPickTo: () => _pick(boarding: false),
                onSwap: () => _set(_to, _from),
              ),
            ),
            if (warning != null) ...[
              const SizedBox(height: 12),
              _AlertWarning(text: warning),
            ],
            const SizedBox(height: 14),
            Reveal(
                once: 'journey-fare',
                order: 1,
                child: _FareCard(from: _from, to: _to, quote: quote)),
            const SizedBox(height: 22),
            Text('Last mile from $_to',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _LastMile(
                    icon: Icons.pedal_bike,
                    label: 'Rickshaw',
                    onTap: () => openLink(
                        context,
                        Links.mapsSearch(
                            'rickshaw stand near $_to metro station Dhaka'))),
                _LastMile(
                    icon: Icons.electric_rickshaw,
                    label: 'CNG',
                    onTap: () => openLink(
                        context,
                        Links.mapsSearch(
                            'CNG stand near $_to metro station Dhaka'))),
                _LastMile(
                    icon: Icons.two_wheeler,
                    label: 'Pathao',
                    onTap: () => openLink(context, Links.pathao)),
                _LastMile(
                    icon: Icons.local_taxi,
                    label: 'Uber',
                    onTap: () => openLink(context, Links.uber)),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// A metro service alert that affects this trip, in the notices' amber.
class _AlertWarning extends StatelessWidget {
  final String text;
  const _AlertWarning({required this.text});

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
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF5C3D00), height: 1.4)),
          ),
        ],
      ),
    );
  }
}

/// From and To, joined by a short line like a route on a ticket.
class _RouteCard extends StatelessWidget {
  final String from;
  final String to;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onSwap;
  const _RouteCard({
    required this.from,
    required this.to,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onSwap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _mist)),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Stack(
              children: [
                // The route line between the two dots.
                const Positioned(
                  left: 23,
                  top: 43,
                  bottom: 43,
                  child:
                      SizedBox(width: 3, child: ColoredBox(color: brandGreen)),
                ),
                Column(
                  children: [
                    _RouteField(
                        key: const ValueKey('route-from'),
                        label: 'From',
                        value: from,
                        dot: brandGreen,
                        onTap: onPickFrom),
                    const Divider(
                        height: 1, indent: 52, endIndent: 8, color: _mist),
                    _RouteField(
                        key: const ValueKey('route-to'),
                        label: 'To',
                        value: to,
                        dot: brandAmber,
                        onTap: onPickTo),
                  ],
                ),
              ],
            ),
          ),
          _SwapButton(onSwap: onSwap),
        ],
      ),
    );
  }
}

class _RouteField extends StatelessWidget {
  final String label;
  final String value;
  final Color dot;
  final VoidCallback onTap;
  const _RouteField(
      {super.key,
      required this.label,
      required this.value,
      required this.dot,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      // At least 72 high, taller when large text wraps a long station name.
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
                boxShadow: [
                  BoxShadow(color: dot.withValues(alpha: 0.35), spreadRadius: 2)
                ],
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
                    Text(label,
                        style: const TextStyle(fontSize: 12, color: _muted)),
                    const SizedBox(height: 2),
                    Text(value,
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: _ink)),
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

/// The fare, the pass fare, and the trip drawn on the whole line.
class _FareCard extends StatelessWidget {
  final String from;
  final String to;
  final FareQuote? quote;
  const _FareCard({required this.from, required this.to, required this.quote});

  @override
  Widget build(BuildContext context) {
    final names = openStations.map((s) => s.name).toList();
    final a = names.indexOf(from), b = names.indexOf(to);
    final stops = (b - a).abs();
    final q = quote;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
          color: brandGreen, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Single ticket',
              style: TextStyle(color: Colors.white70, fontSize: 13)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (c, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(
                                begin: const Offset(0, 0.25), end: Offset.zero)
                            .animate(anim),
                        child: c,
                      ),
                    ),
                    child: Text(
                      q == null ? 'Tk —' : 'Tk ${q.single}',
                      key: ValueKey(q?.single),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 46,
                          fontWeight: FontWeight.w800,
                          height: 1.1),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // The pass fare shrinks to fit large text rather than overflow.
              if (q != null)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text('With MRT / Rapid Pass',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 11)),
                          Text('Tk ${q.withPass}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (q != null) ...[
            const SizedBox(height: 10),
            _SourceChip(exact: q.fromYourTrips),
            if (!q.fromYourTrips) ...[
              const SizedBox(height: 6),
              const Text(
                  'Estimated from distance. The fare chart at the station has the exact fare.',
                  style: TextStyle(
                      color: Colors.white70, fontSize: 12, height: 1.35)),
            ],
          ],
          const SizedBox(height: 18),
          _RouteStrip(count: names.length, from: a, to: b),
          const SizedBox(height: 8),
          // The line's two ends give way (with "…") on narrow screens or large text.
          Row(
            children: [
              Expanded(
                child: Text(names.first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 11)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('$stops ${stops == 1 ? 'stop' : 'stops'}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
              ),
              Expanded(
                child: Text(names.last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 11)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Says where the fare comes from: the rider's own trips, or an estimate.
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
          Icon(exact ? Icons.check_circle : Icons.straighten,
              size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Text(exact ? 'From your trips' : 'Estimate',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// All of Line 6 as a row of dots; the part you ride lights up.
class _RouteStrip extends StatelessWidget {
  final int count;
  final int from;
  final int to;
  const _RouteStrip(
      {required this.count, required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    final lo = from < to ? from : to;
    final hi = from < to ? to : from;
    final strip = SizedBox(
      height: 20,
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            _dot(i, lo, hi),
            if (i < count - 1)
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  height: (i >= lo && i < hi) ? 4 : 2,
                  color: (i >= lo && i < hi) ? brandAmber : Colors.white24,
                ),
              ),
          ],
        ],
      ),
    );
    // A small train above the line glides to where you board.
    return Column(
      children: [
        SizedBox(
          height: 20,
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 650),
            curve: Curves.easeOutCubic,
            alignment: Alignment(count < 2 ? 0 : from / (count - 1) * 2 - 1, 0),
            child: Icon(Icons.tram, size: 18, color: Colors.white.withValues(alpha: 0.9)),
          ),
        ),
        strip,
      ],
    );
  }

  Widget _dot(int i, int lo, int hi) {
    final isFrom = i == from, isTo = i == to;
    final inRide = i > lo && i < hi;
    final size = (isFrom || isTo) ? 16.0 : (inRide ? 7.0 : 6.0);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isFrom
            ? Colors.white
            : (isTo || inRide ? brandAmber : Colors.white38),
        border:
            (isFrom || isTo) ? Border.all(color: brandAmber, width: 3) : null,
      ),
    );
  }
}

/// The station list drawn as the line. The other end of your trip stays marked.
class _LinePickerSheet extends StatelessWidget {
  final String from;
  final String to;
  final bool boarding;
  const _LinePickerSheet(
      {required this.from, required this.to, required this.boarding});

  @override
  Widget build(BuildContext context) {
    final names = openStations.map((s) => s.name).toList();
    final a = names.indexOf(from), b = names.indexOf(to);
    final lo = a < b ? a : b, hi = a < b ? b : a;
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Text(
                boarding ? 'Where do you board?' : 'Where do you get off?',
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w700, color: _ink)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(boarding ? 'Getting off at $to' : 'Boarding at $from',
                style: const TextStyle(fontSize: 13, color: _muted)),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 0, 20, 24),
              itemCount: names.length,
              itemBuilder: (context, i) {
                final isFrom = i == a, isTo = i == b;
                final inRange = i >= lo && i <= hi;
                return _StationRow(
                  name: names[i],
                  isFirst: i == 0,
                  isLast: i == names.length - 1,
                  topActive: i > lo && i <= hi,
                  bottomActive: i >= lo && i < hi,
                  dotColor: isFrom
                      ? brandGreen
                      : isTo
                          ? brandAmber
                          : inRange
                              ? brandGreen
                              : const Color(0xFFB8C2BD),
                  big: isFrom || isTo,
                  tag: isFrom ? 'From' : (isTo ? 'To' : null),
                  onTap: () => Navigator.of(context).pop(names[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _StationRow extends StatelessWidget {
  final String name;
  final bool isFirst;
  final bool isLast;
  final bool topActive;
  final bool bottomActive;
  final Color dotColor;
  final bool big;
  final String? tag;
  final VoidCallback onTap;
  const _StationRow({
    required this.name,
    required this.isFirst,
    required this.isLast,
    required this.topActive,
    required this.bottomActive,
    required this.dotColor,
    required this.big,
    required this.tag,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const idle = Color(0xFFDDE3DF);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Column(
                    children: [
                      Expanded(
                          child: Container(
                              width: 4,
                              color: isFirst
                                  ? Colors.transparent
                                  : (topActive ? brandGreen : idle))),
                      Expanded(
                          child: Container(
                              width: 4,
                              color: isLast
                                  ? Colors.transparent
                                  : (bottomActive ? brandGreen : idle))),
                    ],
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: big ? 22 : 14,
                    height: big ? 22 : 14,
                    decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Text(name,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: big ? FontWeight.w700 : FontWeight.w500)),
            ),
            if (tag != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                    color: dotColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20)),
                child: Text(tag!,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: dotColor)),
              ),
          ],
        ),
      ),
    );
  }
}

class _LastMile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _LastMile(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: _ink,
        side: const BorderSide(color: _mist),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

/// Swaps From and To; the arrows turn half a circle each time.
class _SwapButton extends StatefulWidget {
  final VoidCallback onSwap;
  const _SwapButton({required this.onSwap});

  @override
  State<_SwapButton> createState() => _SwapButtonState();
}

class _SwapButtonState extends State<_SwapButton> {
  double _turns = 0;

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: 'Swap stations',
      onPressed: () {
        setState(() => _turns += 0.5);
        widget.onSwap();
      },
      icon: AnimatedRotation(
        turns: _turns,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutBack,
        child: const Icon(Icons.swap_vert),
      ),
    );
  }
}
