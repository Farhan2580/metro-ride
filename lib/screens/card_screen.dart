// "My card": the drawn card, the trips by day with details on tap, then what
// they add up to and the PDF statement, and the card tools.

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../data/stations.dart';
import '../models.dart';
import '../services/app_store.dart';
import '../services/date_text.dart';
import '../services/statement_files.dart';
import '../services/trip_history.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/metro_card.dart';
import '../widgets/motion.dart';
import '../widgets/scan_sheet.dart';
import 'statement_screen.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);
const _mint = Color(0xFFCFE7DF);

const _firstPage = 5; // records shown before "Show more"
const _pageSize = 10;

String _keyOf(HistoryEntry e) => '${e.tx.rawHex}|${e.tx.balanceAfter}|${e.tx.fromStation}|${e.tx.toStation}';

class CardScreen extends StatefulWidget {
  const CardScreen({super.key});

  @override
  State<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends State<CardScreen> {
  bool _showRaw = false;
  int _visible = _firstPage;
  // Opened rows, by record: a new scan adds rows on top, so positions shift.
  final Set<String> _open = {};
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _backup(AppStore store) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final name = 'Dhaka Metro Ride backup ${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.json';
    try {
      await StatementFiles.saveToDownloads(name, Uint8List.fromList(utf8.encode(store.backupJson())), mime: 'application/json');
      messenger.showSnackBar(SnackBar(content: Text('Backup saved to Downloads as "$name"')));
    } on StatementSaveException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message.replaceAll('the PDF', 'the backup'))));
    }
  }

  Future<void> _restore(AppStore store) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final text = await StatementFiles.pickTextFile();
      if (text == null) return;
      final waitingBefore = store.pendingRecharge;
      final added = await store.restoreBackup(text);
      final waiting = store.pendingRecharge != waitingBefore ? store.pendingRecharge : 0;
      final said = [
        if (added > 0) 'Restored $added ${added == 1 ? 'record' : 'records'}.',
        if (waiting > 0) 'Tk $waiting is waiting at an AVM.',
      ];
      messenger.showSnackBar(SnackBar(
        content: Text(said.isEmpty ? 'Nothing new in that backup.' : said.join(' ')),
      ));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on PlatformException {
      messenger.showSnackBar(const SnackBar(content: Text('Could not read that file.')));
    }
  }

  void _copy(AppStore store) {
    Clipboard.setData(ClipboardData(text: store.lostCardRecord()));
    // Android 13+ shows its own "Copied" message, so the button says it here.
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final card = store.latest;
        final entries = card == null ? const <HistoryEntry>[] : store.historyFor(card.cardId);
        final shown = entries.length < _visible ? entries.length : _visible;
        final hidden = entries.length - shown;

        // What's shown, grouped by calendar day, newest first.
        final groups = <String, List<int>>{};
        for (var i = 0; i < shown; i++) {
          groups.putIfAbsent(dayLabel(entries[i].when), () => []).add(i);
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            const PageTitle('My card'),
            const SizedBox(height: 16),
            Reveal(once: 'card-header', order: 0, child: _Header(card: card, busy: store.busy)),
            if (card == null)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Text('Tap your card on the back of the phone to see your trips here.',
                    style: TextStyle(fontSize: 15, color: _muted)),
              )
            else ...[
              if (entries.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Text('No trips on this card yet. They show up after your first ride.',
                      style: TextStyle(fontSize: 15, color: _muted, height: 1.4)),
                )
              else ...[
                const SizedBox(height: 26),
                const Text('Trips', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _ink)),
                const SizedBox(height: 2),
                const Text('Newest first. Tap a trip to see more.', style: TextStyle(fontSize: 13, color: _muted)),
                // Each day's box, then its trips, arrive one after another the
                // first time they show. Keyed by record, so a new scan adding
                // rows on top doesn't move an open row's state to another trip.
                for (final g in groups.entries)
                  Reveal(
                    key: ValueKey('day-${g.key}'),
                    once: 'card-day-${g.key}',
                    order: 1 + g.value.first % 6,
                    child: _DayGroup(
                      label: g.key,
                      children: [
                        for (final i in g.value)
                          Reveal(
                            key: ValueKey(_keyOf(entries[i])),
                            once: 'trip-${_keyOf(entries[i])}',
                            order: 1 + i % 6,
                            child: _EntryRow(
                              entry: entries[i],
                              open: _open.contains(_keyOf(entries[i])),
                              showRaw: _showRaw,
                              onTap: () => setState(() {
                                final k = _keyOf(entries[i]);
                                if (!_open.remove(k)) _open.add(k);
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                if (hidden > 0)
                  _MoreButton(
                    label: 'Show ${hidden < _pageSize ? hidden : _pageSize} older records',
                    icon: Icons.expand_more,
                    onTap: () => setState(() => _visible += _pageSize),
                  )
                else if (entries.length > _firstPage)
                  _MoreButton(
                    label: 'Show fewer',
                    icon: Icons.expand_less,
                    onTap: () => setState(() {
                      _visible = _firstPage;
                      _open.retainAll({for (final e in entries.take(_firstPage)) _keyOf(e)});
                    }),
                  ),
                const SizedBox(height: 20),
                const Text(
                  'Your card keeps only its last 10 records. Dhaka Metro Ride keeps every record it reads, '
                  'so scan after your trips to keep your statement complete.',
                  style: TextStyle(fontSize: 13, color: _muted, height: 1.4),
                ),
                const SizedBox(height: 20),
                // Rises in as it scrolls into view.
                Reveal(once: 'card-statement', order: 0, child: _StatementPanel(card: card, entries: entries)),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _copy(store),
                // The icon turns into a tick and the words change in place.
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutBack,
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: child)),
                  child: Icon(_copied ? Icons.check : Icons.content_copy, key: ValueKey(_copied), size: 18),
                ),
                label: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  child: Text(_copied ? 'Copied' : 'Copy card record (for a lost card)', key: ValueKey(_copied)),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _backup(store),
                      icon: const Icon(Icons.save_alt, size: 18),
                      label: const Text('Back up trips to Downloads', textAlign: TextAlign.center),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _restore(store),
                      icon: const Icon(Icons.restore, size: 18),
                      label: const Text('Restore from a backup', textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ),
              if (entries.isNotEmpty)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show raw card data', style: TextStyle(fontSize: 14)),
                  value: _showRaw,
                  onChanged: (v) => setState(() => _showRaw = v),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final CardReading? card;
  final bool busy;
  const _Header({required this.card, required this.busy});

  @override
  Widget build(BuildContext context) {
    final c = card;
    final tooLow = c != null && !c.isDemo && c.balance < 18;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetroCard(card: c, backFacts: c == null ? null : cardBackFacts(c)),
        if (tooLow) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: const Color(0xFFFFE7BF), borderRadius: BorderRadius.circular(14)),
            child: const Row(
              children: [
                Icon(Icons.info_outline, size: 18, color: Color(0xFF8A5A00)),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Recharge before your next ride. The shortest trip costs Tk 18 with your pass.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF5C3D00), fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: busy ? null : () => showScanSheet(context),
          icon: const Icon(Icons.contactless),
          label: Text(c == null ? 'Tap card to read' : 'Read card again'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
      ],
    );
  }
}

/// After the trips: what all the saved records add up to, and the way to the
/// PDF statement made of them.
class _StatementPanel extends StatelessWidget {
  final CardReading card;
  final List<HistoryEntry> entries;
  const _StatementPanel({required this.card, required this.entries});

  @override
  Widget build(BuildContext context) {
    final s = HistorySummary.of(entries);
    const big = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _ink, height: 1.25);
    const body = TextStyle(fontSize: 14, color: _muted, height: 1.4);
    final extras = [
      if (s.recharged > 0) 'Tk ${s.recharged} recharged.',
      if (s.saved > 0) 'Your pass saved you Tk ${s.saved}.',
    ].join(' ');
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _mist),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(color: _mint, shape: BoxShape.circle),
                child: const Icon(Icons.picture_as_pdf_outlined, size: 20, color: brandGreen),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Statement', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _ink)),
                    Text(
                      s.from == null ? 'Your records' : '${shortDate(s.from!)} to ${shortDate(s.to!)}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // The totals count up from zero when the panel first comes into view
          // (the list builds it only as it scrolls near).
          CountUp(
            once: 'card-totals',
            builder: (_, t) => Text(
              '${(s.trips * t).round()} ${s.trips == 1 ? 'trip' : 'trips'}, Tk ${(s.fares * t).round()} on fares',
              style: big,
            ),
          ),
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(extras, style: body),
          ],
          if (s.topRoute != null) Text('Most used: ${s.topRoute}, ${s.topRouteTrips} trips.', style: body),
          const Divider(height: 28, color: _mist),
          const Text(
            'Every trip and recharge Dhaka Metro Ride has saved for this card, as a PDF to share or print.',
            style: body,
          ),
          const SizedBox(height: 14),
          Pressable(
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => StatementScreen(card: card, entries: entries),
              )),
              icon: const Icon(Icons.download_rounded),
              label: const Text('Download statement (PDF)'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayGroup extends StatelessWidget {
  final String label;
  final List<Widget> children;
  const _DayGroup({required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
          child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _muted)),
        ),
        Material(
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: _mist)),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 52, color: _mist),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One trip or recharge; tapping it opens the details underneath.
class _EntryRow extends StatelessWidget {
  final HistoryEntry entry;
  final bool open;
  final bool showRaw;
  final VoidCallback onTap;
  const _EntryRow({required this.entry, required this.open, required this.showRaw, required this.onTap});

  /// An open row's background: a breath of green.
  static const _openTint = Color(0xFFF2F8F5);

  @override
  Widget build(BuildContext context) {
    // The row's own surface warms to the tint as it opens; the ripple draws on it.
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: open ? _openTint : Colors.white),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
      builder: (_, color, child) => Material(color: color, child: child),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              entry.isRecharge ? _rechargeLine() : _tripLine(),
              _Unfold(open: open, child: _Details(entry)),
              if (showRaw)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 36),
                  child: Text(entry.tx.rawHex,
                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: _muted)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static const _station = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _ink);

  Widget _tripLine() {
    final tx = entry.tx;
    final fare = entry.fare;
    return Row(
      children: [
        // The trip drawn as a short piece of line.
        SizedBox(
          width: 22,
          height: 58,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              const Positioned(top: 14, bottom: 14, child: SizedBox(width: 2, child: ColoredBox(color: brandGreen))),
              Positioned(top: 5, child: _dot(brandGreen)),
              Positioned(bottom: 5, child: _dot(brandAmber)),
            ],
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 22,
                child: Row(
                  children: [
                    Flexible(child: Text(stationName(tx.fromStation), overflow: TextOverflow.ellipsis, style: _station)),
                    if (entry.when != null) ...[
                      const SizedBox(width: 8),
                      Text(hourLabel(entry.when!), style: const TextStyle(fontSize: 12, color: _muted)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 22,
                child: Text(stationName(tx.toStation), overflow: TextOverflow.ellipsis, style: _station),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(fare == null ? '' : '− Tk $fare',
                style: TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700, color: entry.fareIsBorrowed ? _muted : _ink)),
            const SizedBox(height: 14),
            Text('Tk ${tx.balanceAfter} left', style: const TextStyle(fontSize: 12, color: _muted)),
          ],
        ),
      ],
    );
  }

  Widget _rechargeLine() {
    final tx = entry.tx;
    final amount = entry.rechargeAmount;
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(color: _mint, shape: BoxShape.circle),
          child: const Icon(Icons.add, size: 16, color: brandGreen),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Recharge', style: _station),
              Text(
                'at ${stationName(tx.fromStation)}${entry.when != null ? ', ${hourLabel(entry.when!)}' : ''}',
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(amount == null ? '' : '+ Tk $amount',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: brandGreen)),
            Text('Tk ${tx.balanceAfter} left', style: const TextStyle(fontSize: 12, color: _muted)),
          ],
        ),
      ],
    );
  }

  static Widget _dot(Color c) => Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
      );
}

class _Details extends StatelessWidget {
  final HistoryEntry entry;
  const _Details(this.entry);

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final w = e.when;
    final before = e.balanceBefore;
    final stations = e.isRecharge ? null : stationsBetween(e.tx.fromStation, e.tx.toStation);
    final single = e.singleTicketFare;

    final facts = <(String, String)>[
      ('When', w == null ? 'Not on card' : '${longDate(w)}, around ${hourLabel(w)}'),
      if (e.isRecharge) ...[
        ('Where', '${stationName(e.tx.fromStation)} station'),
        if (e.rechargeAmount != null) ('Added', 'Tk ${e.rechargeAmount}'),
      ] else ...[
        if (stations != null) ('Ride', '$stations ${stations == 1 ? 'station' : 'stations'}'),
        if (e.fare != null)
          (
            'Fare',
            e.fareIsBorrowed
                ? 'About Tk ${e.fare}, from your other trips on this route'
                : 'Tk ${e.fare} with your pass.${single != null ? ' A single ticket costs Tk $single.' : ''}',
          ),
      ],
      ('Balance', before == null ? 'Tk ${e.tx.balanceAfter} after' : 'Tk $before before, Tk ${e.tx.balanceAfter} after'),
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12, left: 36),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      // White on the open row's tint.
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _mint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, value) in facts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 64, child: Text(label, style: const TextStyle(fontSize: 12.5, color: _muted))),
                  Expanded(child: Text(value, style: const TextStyle(fontSize: 13.5, color: _ink, height: 1.35))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Unfolds its child downward (grows, fades in, drifts into place) and folds
/// it away again. The child is only built while it shows.
class _Unfold extends StatefulWidget {
  final bool open;
  final Widget child;
  const _Unfold({required this.open, required this.child});

  @override
  State<_Unfold> createState() => _UnfoldState();
}

class _UnfoldState extends State<_Unfold> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    reverseDuration: const Duration(milliseconds: 240),
    value: widget.open ? 1 : 0,
  )..addStatusListener((s) {
      // Folded away: drop the child.
      if (s == AnimationStatus.dismissed && mounted) setState(() {});
    });
  late final Animation<double> _size =
      CurvedAnimation(parent: _c, curve: const Cubic(0.2, 0.9, 0.3, 1), reverseCurve: Curves.easeInCubic);
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.25, 1, curve: Curves.easeOut),
    reverseCurve: const Interval(0.45, 1, curve: Curves.easeIn),
  );

  @override
  void didUpdateWidget(_Unfold old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) widget.open ? _c.forward() : _c.reverse();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_c.isDismissed) return const SizedBox(width: double.infinity);
    return SizeTransition(
      sizeFactor: _size,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _fade,
        child: AnimatedBuilder(
          animation: _size,
          builder: (_, child) => Transform.translate(offset: Offset(0, (1 - _size.value) * -10), child: child),
          child: widget.child,
        ),
      ),
    );
  }
}

class _MoreButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _MoreButton({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(46),
          foregroundColor: brandGreen,
          side: const BorderSide(color: _mist),
          backgroundColor: Colors.white,
        ),
      ),
    );
  }
}
