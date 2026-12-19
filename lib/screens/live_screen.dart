// Live: where trains probably are on Line 6 right now, worked out from the
// timetable (see services/timetable.dart), and when the next train reaches
// your station. Opens on the 3D map over the city (widgets/live_3d_map.dart);
// "Line" shows the whole line as a diagram, where trains toward Motijheel run
// down the left lane and trains toward Uttara North up the right lane. On the
// map the trains are heard too, unless muted or the phone is on silent.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/stations.dart';
import '../services/alert_book.dart';
import '../services/app_store.dart';
import '../services/service_alerts.dart';
import '../services/sounds.dart';
import '../services/timetable.dart';
import '../theme.dart';
import '../widgets/live_3d_map.dart';
import '../widgets/motion.dart';
import '../widgets/metro_card.dart' show SkyMood, moodAt;

const _southColor = Color(0xFF2E86DE);
const _northColor = Color(0xFFE4503B);
const _lane = 14.0; // each direction's lane, either side of the line

String _clock(double minutes) {
  final h = minutes ~/ 60, m = (minutes % 60).round();
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

String _eta(double m) => m < 1 ? 'Now' : '${m.round()} min';

int _defaultStation() {
  final names = openStations.map((s) => s.name).toList();
  final store = AppStore.instance;
  final card = store.latest;
  if (card != null) {
    for (final e in store.historyFor(card.cardId)) {
      if (e.isRecharge) continue;
      final i = names.indexOf(stationName(e.tx.fromStation));
      if (i >= 0) return i;
      break;
    }
  }
  return names.indexOf('Farmgate');
}


// --------------------------------------------------------------- live line

/// Builds the 3D map for a station; tests pass a stand-in.
typedef LiveMapBuilder = Widget Function(int station, bool follow, bool sound);

class LiveScreen extends StatefulWidget {
  /// Null starts on the rider's usual station.
  final int? station;

  final LiveMapBuilder map;

  /// The time Live works from (tests pin it).
  final DateTime Function() clock;
  const LiveScreen({super.key, this.station, this.map = live3dMap, this.clock = DateTime.now});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  late int _station = widget.station ?? _defaultStation();
  bool _showMap = true;
  bool _follow = false;
  late DateTime _now = widget.clock();
  Timer? _timer;
  final _stationKey = GlobalKey();

  /// Scrolls the line so your station sits a little above the middle.
  void _showStation() {
    final ctx = _stationKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(ctx,
        alignment: 0.4, duration: const Duration(milliseconds: 700), curve: Curves.easeOutCubic);
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      // While this tab is hidden its tickers are off; skip the work too.
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      setState(() => _now = widget.clock());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _showStation());
    Sounds.instance.liveOn.addListener(_soundChanged);
    Sounds.instance.silent.addListener(_soundChanged);
  }

  @override
  void dispose() {
    _timer?.cancel();
    Sounds.instance.liveOn.removeListener(_soundChanged);
    Sounds.instance.silent.removeListener(_soundChanged);
    super.dispose();
  }

  void _soundChanged() {
    if (mounted) setState(() {});
  }

  void _speaker() {
    final sounds = Sounds.instance;
    if (sounds.silent.value) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Your phone is on silent. Turn its sound on to hear the trains.')));
      return;
    }
    sounds.setLiveOn(!sounds.liveOn.value);
  }

  /// The alert to show over Live, if any: a closure, closed stations, or a
  /// delay or change of hours that is on now (the trains stay drawn for those).
  String? _alertLine(AlertBook book, ServiceAlert? closure) {
    if (closure != null) return 'No trains now: ${closure.title}';
    final shut = book.closedStationsAt(_now).toList()..sort();
    if (shut.isNotEmpty) {
      return '${shut.map((i) => openStations[i].name).join(', ')} closed: trains pass without stopping';
    }
    for (final a in book.current(_now)) {
      if ((a.kind == AlertKind.delay || a.kind == AlertKind.hours) && a.coversAt(_now)) return a.title;
    }
    return null;
  }

  /// What to say when no train is running: today's first train, or tomorrow's.
  String _closedNote(Timetable today, double m) {
    if (m < today.firstSouth) return 'No trains yet. The first leaves Uttara North at ${_clock(today.firstSouth)}.';
    final tomorrow = Timetable.forDay(_now.add(const Duration(days: 1)));
    return 'No more trains today. Tomorrow the first leaves Uttara North at ${_clock(tomorrow.firstSouth)}.';
  }

  @override
  Widget build(BuildContext context) {
    final night = moodAt(_now) == SkyMood.night;
    final bg = night ? const Color(0xFF0B1630) : const Color(0xFFF4F6F3);
    final ink = night ? Colors.white : const Color(0xFF14211D);
    final muted = night ? const Color(0xFF9FB2D6) : const Color(0xFF4A5752);
    final names = openStations.map((s) => s.name).toList();
    final tt = Timetable.forDay(_now);
    final m = minuteOfDay(_now);

    // A metro service alert can stop every train, or close some stations.
    final book = AlertBook.instance;
    final closure = book.closureAt(_now);
    final trains = <(String, double, bool)>[];
    if (closure == null) {
      for (final south in [true, false]) {
        for (final d in tt.departures(south: south)) {
          final p = trainAt(d, m, south: south);
          if (p != null) trains.add(('${south ? 's' : 'n'}$d', p, south));
        }
      }
    }
    final s = closure == null ? nextAt(tt, _station, m, south: true) : null;
    final n = closure == null ? nextAt(tt, _station, m, south: false) : null;
    final running = trains.isNotEmpty;
    final alert = _alertLine(book, closure);

    final stamp = alert ?? 'Estimated from the timetable, ${_clock(m)}';
    final next = _NextTrains(
      station: names[_station],
      south: _station < lineSegments ? s : null,
      north: _station > 0 ? n : null,
      closedNote: closure != null
          ? 'No trains now: ${closure.title}.${closure.back == null ? '' : ' Trains back ${closure.back}.'}'
          : running
              ? null
              : _closedNote(tt, m),
      night: night,
      onPick: () async {
        final picked = await showModalBottomSheet<int>(
          context: context,
          showDragHandle: true,
          builder: (_) => ListView(
            shrinkWrap: true,
            children: [
              for (var i = 0; i < names.length; i++)
                ListTile(
                  title: Text(names[i]),
                  trailing: i == _station ? const Icon(Icons.check, color: brandGreen) : null,
                  onTap: () => Navigator.of(context).pop(i),
                ),
            ],
          ),
        );
        if (picked == null) return;
        setState(() => _station = picked);
        WidgetsBinding.instance.addPostFrameCallback((_) => _showStation());
      },
    );

    // The map is a platform view: build it only while this tab shows.
    final visible = TickerMode.valuesOf(context).enabled;
    final mapView = Stack(
      children: [
        Positioned.fill(
          child: visible
              ? widget.map(_station, _follow, Sounds.instance.liveHeard)
              : const ColoredBox(color: Color(0xFFE6EBE8)),
        ),
        // The clock is in the status bar; the label matters more here.
        Positioned(
          top: 10,
          left: 12,
          right: 64, // clear of the map credits button
          child: Align(
            alignment: Alignment.centerLeft,
            child: _EstimatePill(text: alert ?? 'Estimated from the timetable', alert: alert != null),
          ),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: 14,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                children: [
                  _SpeakerButton(
                    on: Sounds.instance.liveOn.value,
                    silent: Sounds.instance.silent.value,
                    onPressed: _speaker,
                  ),
                  const SizedBox(width: 12),
                  // With very large text the button shrinks a little rather than overflow.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: _FollowButton(
                          on: _follow, enabled: running, onPressed: () => setState(() => _follow = !_follow)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              next,
            ],
          ),
        ),
      ],
    );

    // The next trains stay pinned on top; only the line scrolls.
    final lineView = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Color(0xFFE4503B), shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(stamp, style: TextStyle(fontSize: 13, color: muted))),
              ],
            ),
            const SizedBox(height: 14),
            next,
          ]),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            children: [
              _Line(
                  names: names,
                  trains: trains,
                  station: _station,
                  stationKey: _stationKey,
                  night: night,
                  ink: ink,
                  muted: muted),
              const SizedBox(height: 18),
              Text(
                'Trains can run a few minutes early or late. Times come from the published timetable, '
                'not from the trains themselves.',
                style: TextStyle(fontSize: 12.5, color: muted, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: ink,
        title: const Text('Live', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          _ViewSwitch(
            map: _showMap,
            night: night,
            onChanged: (map) {
              setState(() {
                _showMap = map;
                _follow = false;
              });
              if (!map) WidgetsBinding.instance.addPostFrameCallback((_) => _showStation());
            },
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: KeyedSubtree(key: ValueKey(_showMap), child: _showMap ? mapView : lineView),
      ),
    );
  }
}

/// "3D map | Line" in the top bar.
class _ViewSwitch extends StatelessWidget {
  final bool map;
  final bool night;
  final ValueChanged<bool> onChanged;
  const _ViewSwitch({required this.map, required this.night, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: true, label: Text('3D map'), icon: Icon(Icons.view_in_ar, size: 18)),
        ButtonSegment(value: false, label: Text('Line'), icon: Icon(Icons.linear_scale, size: 18)),
      ],
      selected: {map},
      showSelectedIcon: false,
      onSelectionChanged: (s) => onChanged(s.first),
      style: SegmentedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: night ? Colors.white70 : const Color(0xFF4A5752),
        selectedForegroundColor: Colors.white,
        selectedBackgroundColor: night ? const Color(0xFF2E4A8A) : brandGreen,
        side: BorderSide(color: night ? const Color(0xFF2A4378) : const Color(0xFFD5DDD8)),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// "Estimated from the timetable", floating over the map.
class _EstimatePill extends StatelessWidget {
  final String text;
  final bool alert; // a metro service alert: an amber dot
  const _EstimatePill({required this.text, this.alert = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: alert ? brandAmber : const Color(0xFFE4503B), shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF14211D))),
          ),
        ],
      ),
    );
  }
}

/// Turns the trains' sounds on the map off and on. With the phone on silent
/// it shows them quiet, and a tap says why.
class _SpeakerButton extends StatelessWidget {
  final bool on;
  final bool silent;
  final VoidCallback onPressed;
  const _SpeakerButton({required this.on, required this.silent, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF13295C);
    final heard = on && !silent;
    return IconButton.filled(
      tooltip: silent ? 'Phone on silent' : (on ? 'Mute train sounds' : 'Play train sounds'),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: heard ? navy : const Color(0xFF6B7672),
        elevation: 3,
        shadowColor: Colors.black38,
      ),
      icon: Icon(heard ? Icons.volume_up_rounded : Icons.volume_off_rounded),
    );
  }
}

/// Rides the camera with the next train coming to your station.
class _FollowButton extends StatelessWidget {
  final bool on;
  final bool enabled;
  final VoidCallback onPressed;
  const _FollowButton({required this.on, required this.enabled, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF13295C);
    return FilledButton.icon(
      onPressed: enabled ? onPressed : null,
      style: FilledButton.styleFrom(
        backgroundColor: on ? navy : Colors.white,
        foregroundColor: on ? Colors.white : navy,
        elevation: 3,
        shadowColor: Colors.black38,
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
      icon: Icon(on ? Icons.close : Icons.videocam_outlined, size: 18),
      label: Text(on ? 'Stop following' : 'Follow a train'),
    );
  }
}

class _NextTrains extends StatelessWidget {
  final String station;
  final double? south;
  final double? north;
  final String? closedNote;
  final bool night;
  final VoidCallback onPick;
  const _NextTrains({
    required this.station,
    required this.south,
    required this.north,
    required this.closedNote,
    required this.night,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Reveal(once: 'live-next', order: 0, child: Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: night ? const Color(0xFF13295C) : brandGreen,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onPick,
            borderRadius: BorderRadius.circular(10),
            // One line that gives way with "…" for long names or large text.
            child: Row(
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'Next trains at ', style: TextStyle(color: Colors.white70)),
                      TextSpan(text: station, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
                const Icon(Icons.expand_more, color: Colors.white, size: 20),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (closedNote != null)
            Text(closedNote!, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35))
          else
            Row(
              children: [
                if (south != null)
                  Expanded(child: _Eta(toward: 'Motijheel', minutes: south!, icon: Icons.south, color: _southColor)),
                if (south != null && north != null) const SizedBox(width: 12),
                if (north != null)
                  Expanded(child: _Eta(toward: 'Uttara North', minutes: north!, icon: Icons.north, color: _northColor)),
              ],
            ),
        ],
      ),
    ));
  }
}

class _Eta extends StatelessWidget {
  final String toward;
  final double minutes;
  final IconData icon;
  final Color color;
  const _Eta({required this.toward, required this.minutes, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                    color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                child: Icon(icon, size: 11, color: Colors.white),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text('To $toward',
                    overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Text(_eta(minutes),
                key: ValueKey(_eta(minutes)),
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

/// The whole line top to bottom: trains to Motijheel run down the left lane,
/// trains to Uttara North up the right lane.
class _Line extends StatelessWidget {
  final List<String> names;
  final List<(String, double, bool)> trains;
  /// Null starts on the rider's usual station.
  final int? station;
  final bool night;
  final Color ink;
  final Color muted;
  final GlobalKey stationKey;
  const _Line({
    required this.names,
    required this.trains,
    required this.station,
    required this.night,
    required this.ink,
    required this.muted,
    required this.stationKey,
  });

  static const rowH = 58.0;
  static const lineX = 64.0;

  @override
  Widget build(BuildContext context) {
    final height = names.length * rowH;
    final rail = night ? const Color(0xFF2A4378) : const Color(0xFFD5DDD8);
    return Reveal(once: 'live-line', order: 1, child: Container(
      decoration: BoxDecoration(
        color: night ? const Color(0xFF101F42) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: night ? const Color(0xFF1E3566) : const Color(0xFFD5DDD8)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            // the two rails
            for (final dx in [-_lane, _lane])
              Positioned(
                left: lineX + dx - 1.5,
                top: rowH / 2,
                bottom: rowH / 2,
                child: Container(width: 3, color: rail),
              ),
            for (var i = 0; i < names.length; i++)
              Positioned(
                key: i == station ? stationKey : null,
                left: 0,
                right: 0,
                top: i * rowH,
                height: rowH,
                child: Row(
                  children: [
                    // A platform across both lanes.
                    const SizedBox(width: lineX - _lane - 10),
                    _Glow(
                      on: i == station,
                      child: Container(
                        width: _lane * 2 + 20,
                        height: 16,
                        decoration: BoxDecoration(
                          color: i == station ? brandAmber : (night ? const Color(0xFF101F42) : Colors.white),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: i == station ? brandAmber : rail, width: 3),
                        ),
                      ),
                    ),
                    const SizedBox(width: 22),
                    Expanded(
                      child: Text(
                        names[i],
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: i == station ? FontWeight.w800 : FontWeight.w500,
                          color: i == station ? ink : muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            for (final (id, p, south) in trains)
              AnimatedPositioned(
                key: ValueKey(id),
                duration: const Duration(seconds: 1),
                curve: Curves.linear,
                left: lineX + (south ? -_lane : _lane) - 7,
                top: p * rowH + rowH / 2 - 17,
                child: _TrainGlyph(south: south, night: night),
              ),
          ],
        ),
      ),
    ));
  }
}

/// A short train seen from above, nose first; lit windows at night.
class _TrainGlyph extends StatelessWidget {
  final bool south;
  final bool night;
  const _TrainGlyph({required this.south, required this.night});

  @override
  Widget build(BuildContext context) {
    final body = Container(
      width: 14,
      height: 34,
      decoration: BoxDecoration(
        color: south ? _southColor : _northColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4), bottom: Radius.circular(9)),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 6,
              height: 5,
              decoration: BoxDecoration(
                color: night ? const Color(0xFFFFD66B) : Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
        ],
      ),
    );
    // Drawn pointing down; northbound trains turn round to point up.
    return south ? body : RotatedBox(quarterTurns: 2, child: body);
  }
}

/// Your station's platform breathes a soft amber glow, so it's easy to find.
class _Glow extends StatefulWidget {
  final bool on;
  final Widget child;
  const _Glow({required this.on, required this.child});

  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (widget.on) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_Glow old) {
    super.didUpdateWidget(old);
    if (widget.on && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.on) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.on) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(
              color: brandAmber.withValues(alpha: 0.25 + 0.35 * _c.value),
              blurRadius: 6 + 10 * _c.value,
              spreadRadius: 1 + 3 * _c.value,
            ),
          ],
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}
