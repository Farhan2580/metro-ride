// Recharge: pay online on the official Rapid Pass site, then load the money
// onto the card at a station's AVM. The page shows where the money is on that
// path, what to do now, and how long an amount lasts for this rider.

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services/app_store.dart';
import '../services/links.dart';
import '../services/sounds.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/scan_sheet.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _mist = Color(0xFFD5DDD8);
const _page = Color(0xFFF4F6F3);
const _warnFill = Color(0xFFFFF6E5);
const _warnEdge = Color(0xFFF1D49A);
const _warnIcon = Color(0xFF8A5A00);
const _warnText = Color(0xFF5C3D00);
const _amounts = [100, 200, 500, 1000];

/// Where the money is: still to pay, paid and waiting at an AVM, or on the card.
enum _Stage { pay, avm, landed }

class RechargeScreen extends StatefulWidget {
  const RechargeScreen({super.key});

  @override
  State<RechargeScreen> createState() => _RechargeScreenState();
}

class _RechargeScreenState extends State<RechargeScreen> {
  final _store = AppStore.instance;
  int _amount = 500;

  /// Set when a read on this page cleared the waiting money: (amount, balance).
  (int, int)? _landed;
  int _lastPending = 0;
  DateTime? _lastRead;

  @override
  void initState() {
    super.initState();
    // What the card looked like when the page opened, to notice the money land.
    _lastPending = _store.pendingRecharge;
    _lastRead = _store.latest?.readAt;
    _store.addListener(_watch);
  }

  @override
  void dispose() {
    _store.removeListener(_watch);
    super.dispose();
  }

  /// A new read that cleared the waiting money means it reached the card.
  void _watch() {
    final card = _store.latest;
    if (_lastPending > 0 && _store.pendingRecharge == 0 && card != null && card.readAt != _lastRead) {
      setState(() => _landed = (_lastPending, card.balance));
      Sounds.instance.play(Sound.landed);
    }
    _lastPending = _store.pendingRecharge;
    _lastRead = card?.readAt;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(
        backgroundColor: _page,
        title: const Text('Recharge', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final pending = _store.pendingRecharge;
          final stage = _landed != null ? _Stage.landed : (pending > 0 ? _Stage.avm : _Stage.pay);
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Reveal(
                once: 'recharge-balance',
                order: 0,
                child: _BalanceHero(card: _store.latest, pending: pending, days: _store.ridingDaysLeft()),
              ),
              const SizedBox(height: 14),
              Reveal(once: 'recharge-path', order: 1, child: _MoneyPath(stage: stage)),
              const SizedBox(height: 14),
              Reveal(
                once: 'recharge-action',
                order: 2,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(anim),
                      child: child,
                    ),
                  ),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  child: switch (stage) {
                    _Stage.pay => _PayCard(
                        key: const ValueKey('pay'),
                        amount: _amount,
                        daysFor: _store.ridingDaysFor,
                        onPick: (a) => setState(() => _amount = a),
                        onOther: _pickOther,
                        onPaid: () {
                          HapticFeedback.mediumImpact();
                          Sounds.instance.play(Sound.paid);
                          _store.setPendingRecharge(_amount);
                        },
                      ),
                    _Stage.avm => Column(
                        key: const ValueKey('avm'),
                        children: [
                          _WaitingCard(
                            pending: pending,
                            onRead: () => showScanSheet(context),
                            onChange: _changePending,
                            onClear: () => _store.setPendingRecharge(0),
                          ),
                          const SizedBox(height: 14),
                          // Paying online again stays one scroll away; it adds to what's waiting.
                          _PayCard(
                            more: true,
                            amount: _amount,
                            daysFor: _store.ridingDaysFor,
                            onPick: (a) => setState(() => _amount = a),
                            onOther: _pickOther,
                            onPaid: () {
                              HapticFeedback.mediumImpact();
                              Sounds.instance.play(Sound.paid);
                              _store.setPendingRecharge(pending + _amount);
                            },
                          ),
                        ],
                      ),
                    _Stage.landed => _LandedCard(
                        key: const ValueKey('landed'),
                        amount: _landed!.$1,
                        balance: _landed!.$2,
                        onDone: () => setState(() => _landed = null),
                      ),
                  },
                ),
              ),
              const SizedBox(height: 14),
              Reveal(once: 'recharge-alert', order: 3, child: _AlertPanel(store: _store)),
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickOther() async {
    final a = await _askAmount(context, title: 'How much will you add?');
    if (a != null && a > 0) setState(() => _amount = a);
  }

  Future<void> _changePending() async {
    final a = await _askAmount(context, title: 'How much did you pay?');
    if (a != null && a > 0) await _store.setPendingRecharge(a);
  }
}

/// Asks for an amount in taka; null when cancelled.
Future<int?> _askAmount(BuildContext context, {required String title}) {
  final controller = TextEditingController();
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
        decoration: const InputDecoration(prefixText: 'Tk ', hintText: '500'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(int.tryParse(controller.text)),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

/// The balance on the app's green, what it lasts, and what's on its way.
class _BalanceHero extends StatelessWidget {
  final CardReading? card;
  final int pending;
  final double? days;
  const _BalanceHero({required this.card, required this.pending, required this.days});

  /// The shortest trip with an MRT or Rapid Pass.
  static const _cheapestTrip = 18;

  @override
  Widget build(BuildContext context) {
    final c = card;
    final short = c == null || c.isDemo ? 0 : _cheapestTrip - c.balance;
    final d = days;
    final lasts = d == null
        ? null
        : d < 1
            ? 'Less than a day of riding'
            : 'About ${d.floor()} ${d.floor() == 1 ? 'day' : 'days'} of riding';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14725F), brandGreen, Color(0xFF0A4339)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Card balance', style: TextStyle(color: Colors.white70, fontSize: 13))),
              if (c != null)
                Text('•••• ${c.shortId}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12, letterSpacing: 1.2)),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: c == null
                ? const Text('Tk —', style: _bigWhite)
                : CountUp(
                    once: 'recharge-balance-count',
                    builder: (context, t) => Text('Tk ${(c.balance * t).round()}', style: _bigWhite),
                  ),
          ),
          if (lasts != null) Text(lasts, style: const TextStyle(color: Colors.white70, fontSize: 14)),
          if (short > 0) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 18, color: brandAmber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Add at least Tk $short to ride the shortest trip.',
                      style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ],
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: pending <= 0
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                          decoration:
                              BoxDecoration(color: const Color(0xFFFFE7BF), borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.schedule, size: 15, color: _warnIcon),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text('Tk $pending waiting at an AVM',
                                    style:
                                        const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _warnText)),
                              ),
                            ],
                          ),
                        ),
                        if (c != null)
                          Text('After the AVM tap: Tk ${c.balance + pending}',
                              style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

const _bigWhite = TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w800, height: 1.1);

/// Pay online, tap at an AVM, read it here: a taka coin glides to where the
/// money is, and what to do next pulses softly.
class _MoneyPath extends StatelessWidget {
  final _Stage stage;
  const _MoneyPath({required this.stage});

  static const _labels = ['Pay online', 'Tap at an AVM', 'Read it here'];

  @override
  Widget build(BuildContext context) {
    final at = stage.index; // 0 pay, 1 at the AVM, 2 on the card
    final now = switch (stage) {
      _Stage.pay => 'Now: pay on the official Rapid Pass site.',
      _Stage.avm => 'Now: tap your card on an AVM at any station.',
      _Stage.landed => 'Done: the money is on your card.',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _mist)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Recharge without the queue',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 2, 4, 0),
            child: Text('Money paid online reaches your card only after an AVM tap.',
                style: TextStyle(fontSize: 13, color: _muted, height: 1.35)),
          ),
          const SizedBox(height: 8),
          Semantics(
            label: 'Step ${at + 1} of 3: ${_labels[math.min(at, 2)]}',
            excludeSemantics: true,
            child: _PathTrack(at: at, landed: stage == _Stage.landed),
          ),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Text(
                    _labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == at ? FontWeight.w800 : FontWeight.w600,
                      color: i < at || stage == _Stage.landed ? brandGreen : (i == at ? _ink : _muted),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: _page, borderRadius: BorderRadius.circular(14)),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.centerLeft, children: [...previous, if (current != null) current]),
              child: Text(now,
                  key: ValueKey(now),
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _ink, height: 1.35)),
            ),
          ),
        ],
      ),
    );
  }
}

class _PathTrack extends StatefulWidget {
  final int at;
  final bool landed;
  const _PathTrack({required this.at, required this.landed});

  @override
  State<_PathTrack> createState() => _PathTrackState();
}

class _PathTrackState extends State<_PathTrack> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  static const _icons = [Icons.phone_iphone_rounded, Icons.point_of_sale_rounded, Icons.contactless_rounded];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(_PathTrack old) {
    super.didUpdateWidget(old);
    _syncPulse();
  }

  // What to do next pulses; nothing pulses once it's done or with reduced motion.
  void _syncPulse() {
    final still = MediaQuery.of(context).disableAnimations || widget.landed;
    if (still) {
      _pulse.stop();
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return SizedBox(
      height: 92,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        double xOf(double i) => w / 6 + i * w / 3;
        const nodeY = 60.0;
        return TweenAnimationBuilder<double>(
          // The coin starts at "Pay online" and glides to where the money is.
          tween: Tween(begin: 0, end: widget.at.toDouble()),
          duration: still ? Duration.zero : const Duration(milliseconds: 1100),
          curve: Curves.easeInOutCubic,
          builder: (context, p, _) {
            final hop = math.sin((p - p.floorToDouble()) * math.pi) * 12;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // The way, dashed; the part the money has travelled is solid.
                Positioned(
                  left: xOf(0),
                  width: xOf(2) - xOf(0),
                  top: nodeY - 1.5,
                  height: 3,
                  child: CustomPaint(painter: _DashPainter(done: (xOf(p) - xOf(0)) / (xOf(2) - xOf(0)))),
                ),
                for (var i = 0; i < 3; i++)
                  Positioned(
                    left: xOf(i.toDouble()) - 26,
                    top: nodeY - 26,
                    child: _Node(
                      icon: _icons[i],
                      done: i < widget.at || (widget.landed && i == 2),
                      active: i == widget.at && !widget.landed,
                      pulse: _pulse,
                    ),
                  ),
                // The coin rides above the stops, with a small hop between them.
                Positioned(
                  left: xOf(p) - 14,
                  top: 2 - hop,
                  child: const _Coin(),
                ),
              ],
            );
          },
        );
      }),
    );
  }
}

class _DashPainter extends CustomPainter {
  final double done; // 0 to 1
  _DashPainter({required this.done});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final solid = Paint()
      ..color = brandGreen
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final dash = Paint()
      ..color = _mist
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final split = size.width * done.clamp(0.0, 1.0);
    if (split > 0) canvas.drawLine(Offset(0, y), Offset(split, y), solid);
    for (var x = split; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width), y), dash);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.done != done;
}

class _Node extends StatelessWidget {
  final IconData icon;
  final bool done;
  final bool active;
  final Animation<double> pulse;
  const _Node({required this.icon, required this.done, required this.active, required this.pulse});

  @override
  Widget build(BuildContext context) {
    final disc = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? brandGreen : (active ? Colors.white : _page),
        border: Border.all(color: done || active ? brandGreen : _mist, width: 2.5),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: Icon(done ? Icons.check_rounded : icon,
            key: ValueKey(done), size: 24, color: done ? Colors.white : (active ? brandGreen : _muted)),
      ),
    );
    if (!active) return disc;
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: pulse,
            builder: (context, _) {
              final t = pulse.value;
              return IgnorePointer(
                child: Container(
                  width: 52 + 26 * t,
                  height: 52 + 26 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: brandAmber.withValues(alpha: 0.35 * (1 - t)),
                  ),
                ),
              );
            },
          ),
          disc,
        ],
      ),
    );
  }
}

class _Coin extends StatelessWidget {
  const _Coin();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(-0.35, -0.4),
          colors: [Color(0xFFFFD27A), brandAmber, Color(0xFFC9841F)],
          stops: [0, 0.6, 1],
        ),
        boxShadow: [BoxShadow(color: brandAmber.withValues(alpha: 0.45), blurRadius: 8, offset: const Offset(0, 3))],
      ),
      child: const Text('৳',
          textScaler: TextScaler.noScaling,
          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, height: 1)),
    );
  }
}

/// Pick an amount, see how long it lasts, pay, and say so. With [more], some
/// money is already waiting and this adds to it.
class _PayCard extends StatelessWidget {
  final bool more;
  final int amount;
  final double? Function(int taka) daysFor;
  final ValueChanged<int> onPick;
  final VoidCallback onOther;
  final VoidCallback onPaid;
  const _PayCard({
    super.key,
    this.more = false,
    required this.amount,
    required this.daysFor,
    required this.onPick,
    required this.onOther,
    required this.onPaid,
  });

  @override
  Widget build(BuildContext context) {
    final d = daysFor(amount);
    final lasts = d == null
        ? null
        : d < 1
            ? 'Tk $amount is less than a day of riding for you.'
            : 'Tk $amount is about ${d.floor()} ${d.floor() == 1 ? 'day' : 'days'} of riding for you.';
    final custom = !_amounts.contains(amount);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: _mist)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(more ? 'Add more online' : 'How much to add?',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in _amounts) _AmountChip(text: 'Tk $a', selected: a == amount, onTap: () => onPick(a)),
              if (custom) _AmountChip(text: 'Tk $amount', selected: true, onTap: onOther),
              _AmountChip(text: 'Other', selected: false, onTap: onOther),
            ],
          ),
          if (lasts != null) ...[
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a), child: c),
              ),
              layoutBuilder: (current, previous) =>
                  Stack(alignment: Alignment.centerLeft, children: [...previous, if (current != null) current]),
              child: Row(
                key: ValueKey(amount),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.event_available_rounded, size: 18, color: brandGreen),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(lasts,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink, height: 1.35)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => openLink(context, Links.rapidPass),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Pay on Rapid Pass'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onPaid,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(more ? "I've paid Tk $amount more" : "I've paid Tk $amount"),
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline_rounded, size: 16, color: _muted),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                    'Pay with bKash, Nagad, Rocket or a bank card on the official site. Dhaka Metro Ride never handles your money.',
                    style: TextStyle(fontSize: 12.5, color: _muted, height: 1.4)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AmountChip extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback onTap;
  const _AmountChip({required this.text, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedScale(
          scale: selected ? 1.04 : 1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutBack,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? brandGreen : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? brandGreen : _mist, width: 1.5),
              boxShadow: selected
                  ? [BoxShadow(color: brandGreen.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 4))]
                  : null,
            ),
            child: Text(text,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: selected ? Colors.white : _ink)),
          ),
        ),
      ),
    );
  }
}

/// Paid and waiting: the AVM tap is what loads it.
class _WaitingCard extends StatelessWidget {
  final int pending;
  final VoidCallback onRead;
  final VoidCallback onChange;
  final VoidCallback onClear;
  const _WaitingCard(
      {required this.pending, required this.onRead, required this.onChange, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
      decoration: BoxDecoration(
          color: _warnFill, borderRadius: BorderRadius.circular(22), border: Border.all(color: _warnEdge)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(color: Color(0xFFFFE3AE), shape: BoxShape.circle),
                child: const Icon(Icons.point_of_sale_rounded, color: _warnIcon, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tk $pending is waiting at the station',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _warnText)),
                    const SizedBox(height: 4),
                    const Text(
                        'Tap your card on an AVM at any station to load it. Then hold the card to your phone: '
                        'this clears by itself once the balance goes up.',
                        style: TextStyle(fontSize: 13.5, color: _warnText, height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onRead,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              icon: const Icon(Icons.contactless_rounded, size: 20),
              label: const Text('Read card now'),
            ),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                  onPressed: onChange,
                  style: TextButton.styleFrom(foregroundColor: _warnText),
                  child: const Text('Change amount')),
              TextButton(
                  onPressed: onClear,
                  style: TextButton.styleFrom(foregroundColor: _warnText),
                  child: const Text('Clear')),
            ],
          ),
        ],
      ),
    );
  }
}

/// The money is on the card.
class _LandedCard extends StatelessWidget {
  final int amount;
  final int balance;
  final VoidCallback onDone;
  const _LandedCard({super.key, required this.amount, required this.balance, required this.onDone});

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
          color: const Color(0xFFE3F1EC),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: brandGreen.withValues(alpha: 0.25))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: still ? 1 : 0, end: 1),
                duration: const Duration(milliseconds: 700),
                curve: Curves.elasticOut,
                builder: (context, s, child) => Transform.scale(scale: s, child: child),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(color: brandGreen, shape: BoxShape.circle),
                  child: const Icon(Icons.check_rounded, color: Colors.white, size: 28),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tk $amount reached your card',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                    Text('Balance now Tk $balance.', style: const TextStyle(fontSize: 14, color: _muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onDone,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Warn when the balance runs low.
class _AlertPanel extends StatelessWidget {
  final AppStore store;
  const _AlertPanel({required this.store});

  @override
  Widget build(BuildContext context) {
    // Its own Material, so the switch row's ripple shows on the white.
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: _mist)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.notifications_active_outlined, color: brandGreen),
              title: const Text('Low-balance alert', style: TextStyle(fontWeight: FontWeight.w700, color: _ink)),
              subtitle: Text('Warn me when the balance lasts under ${store.alertDays} days'),
              value: store.alertOn,
              onChanged: (v) => store.setAlert(on: v),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              child: store.alertOn
                  ? Slider(
                      value: store.alertDays.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      label: '${store.alertDays} days',
                      onChanged: (v) => store.setAlert(days: v.round()),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
