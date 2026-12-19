// The "hold your card" sheet with motion: the
// card moves onto the back of the phone, waves pulse while it reads, a tick
// pops when it's done, the card shakes when it fails. Has a Cancel button.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../services/app_store.dart';
import '../services/sounds.dart';
import '../theme.dart';
import 'metro_card.dart';

const _ink = Color(0xFF14211D);
const _muted = Color(0xFF4A5752);
const _wave = Color(0xFF2E86DE);

int _sheetsUp = 0; // counted by the sheet itself, so it can't be left stale
DateTime? _closedAt;
const _settle = Duration(seconds: 3);

/// The clock the quiet spell after a read is measured with (tests move it).
DateTime Function() scanClock = DateTime.now;

/// Should a card held to the phone start a read now? Not while this sheet is
/// up, and not for a few seconds after it closes: the moment a read lets go
/// of the card, Android finds the same card again and tells the app, which
/// would start another read, round and round while the card stays on the
/// phone. A card lifted and held again later reads as usual.
bool get cardTapStartsRead {
  final closed = _closedAt;
  if (_sheetsUp > 0) return false;
  if (closed == null) return true;
  final since = scanClock().difference(closed);
  // A clock set back since the last read counts as settled, not as hours to wait.
  return since >= _settle || since.isNegative;
}

Future<void> showScanSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true, // size to the content instead of 9/16 of the screen
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => const _ScanSheet(),
  );
}

/// Turns reader errors into what the rider should do next.
String friendlyScanError(String? raw) {
  final r = (raw ?? '').toLowerCase();
  if (r.contains('timeout')) return 'No card found. Place it flat on the back of the phone, near the middle.';
  if (r.contains('lost') || r.contains('ioexception') || r.contains('transceive')) {
    return 'The card moved before the read finished. Hold it still until the phone buzzes.';
  }
  if (raw == null || raw.isEmpty) return 'Something went wrong. Try again.';
  return raw;
}

enum _Phase { waiting, success, failure }

class _ScanSheet extends StatefulWidget {
  const _ScanSheet();

  @override
  State<_ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<_ScanSheet> with TickerProviderStateMixin {
  late final _approach = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  late final _result = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  _Phase _phase = _Phase.waiting;
  String _error = '';
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _sheetsUp++;
    _start();
  }

  @override
  void dispose() {
    _sheetsUp--;
    _closedAt = scanClock();
    _approach.dispose();
    _pulse.dispose();
    _result.dispose();
    super.dispose();
  }

  void _start() {
    _phase = _Phase.waiting;
    _result.reset();
    _approach.forward(from: 0);
    _pulse.repeat();
    _scan();
  }

  Future<void> _scan() async {
    // Start after this frame: scanCard() notifies listeners, which must not
    // happen while the sheet is still being built.
    await Future<void>.delayed(Duration.zero);
    if (_closed || !mounted) return;
    final store = AppStore.instance;
    final ok = await store.scanCard();
    if (_closed || !mounted) return;
    _pulse.stop();
    if (ok) {
      HapticFeedback.mediumImpact();
      Sounds.instance.play(Sound.cardRead);
      setState(() => _phase = _Phase.success);
      _result.forward(from: 0);
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (mounted && !_closed) {
        _closed = true;
        Navigator.of(context).pop();
      }
    } else {
      HapticFeedback.heavyImpact();
      Sounds.instance.play(Sound.cardError);
      setState(() {
        _phase = _Phase.failure;
        _error = friendlyScanError(store.lastError);
      });
      _result.forward(from: 0);
    }
  }

  /// Cancel (while reading) and Close (after a failure) both end the read at
  /// once, so "Read card again" works straight away.
  Future<void> _cancel() async {
    _closed = true;
    Navigator.of(context).pop();
    await AppStore.instance.cancelScan();
  }

  @override
  Widget build(BuildContext context) {
    final balance = AppStore.instance.latest?.balance;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: const Color(0xFFD5DDD8), borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 12),
            SizedBox(height: 236, child: _illustration()),
            const SizedBox(height: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: switch (_phase) {
                _Phase.waiting => const _Words(
                    key: ValueKey('wait'),
                    title: 'Hold your card on the back of the phone',
                    body: 'Keep it still until the phone buzzes.',
                  ),
                _Phase.success => _Words(
                    key: const ValueKey('ok'),
                    title: 'Card read',
                    body: balance == null ? '' : 'Your balance is Tk $balance.',
                  ),
                _Phase.failure => _Words(key: const ValueKey('fail'), title: "Couldn't read the card", body: _error),
              },
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: switch (_phase) {
                _Phase.waiting => Center(
                    child: TextButton(
                      onPressed: _cancel,
                      style: TextButton.styleFrom(foregroundColor: _muted, minimumSize: const Size(120, 48)),
                      child: const Text('Cancel'),
                    ),
                  ),
                _Phase.success => const SizedBox.shrink(),
                _Phase.failure => Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _cancel,
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                          child: const Text('Close'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => setState(_start),
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                          child: const Text('Try again'),
                        ),
                      ),
                    ],
                  ),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _illustration() {
    return LayoutBuilder(builder: (context, c) {
      final cx = c.maxWidth / 2;
      const cardW = 158.0;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RingsPainter(_pulse, center: Offset(cx, 128), active: _phase == _Phase.waiting),
            ),
          ),
          Positioned(left: cx - 62, top: 8, child: const _PhoneBack()),
          Positioned(
            left: cx - cardW / 2,
            top: 82,
            child: AnimatedBuilder(
              animation: Listenable.merge([_approach, _pulse, _result]),
              builder: (_, child) {
                final t = Curves.easeOutCubic.transform(_approach.value);
                var dx = (1 - t) * -170;
                var dy = (1 - t) * 80;
                final angle = -0.36 + t * 0.26;
                if (_phase == _Phase.waiting && _approach.isCompleted) {
                  dy += math.sin(_pulse.value * 2 * math.pi) * 3;
                }
                if (_phase == _Phase.failure) {
                  dx += math.sin(_result.value * math.pi * 6) * 12 * (1 - _result.value);
                }
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: Transform.rotate(angle: angle, child: child),
                );
              },
              child: const SizedBox(width: cardW, child: MetroCard(showDetails: false)),
            ),
          ),
          if (_phase == _Phase.success)
            Positioned(
              left: cx - 36,
              top: 96,
              child: ScaleTransition(
                scale: CurvedAnimation(parent: _result, curve: Curves.elasticOut),
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: brandGreen,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
                  ),
                  child: const Icon(Icons.check_rounded, color: Colors.white, size: 42),
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _Words extends StatelessWidget {
  final String title;
  final String body;
  const _Words({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: _ink, height: 1.25)),
        const SizedBox(height: 6),
        Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, color: _muted, height: 1.4)),
      ],
    );
  }
}

/// The back of a phone with its camera bump, seen from behind.
class _PhoneBack extends StatelessWidget {
  const _PhoneBack();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 124,
      height: 212,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF1F4F7), Color(0xFFDDE3E9)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFB7C1CB), width: 2),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 0, 0),
      alignment: Alignment.topLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF2B3238),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF66717C), width: 2),
              ),
            ),
        ],
      ),
    );
  }
}

/// Three rings spreading from where the card touches the phone.
class _RingsPainter extends CustomPainter {
  final Animation<double> anim;
  final Offset center;
  final bool active;
  _RingsPainter(this.anim, {required this.center, required this.active}) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    for (var i = 0; i < 3; i++) {
      final t = (anim.value + i / 3) % 1.0;
      canvas.drawCircle(
        center,
        40 + t * 110,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _wave.withValues(alpha: (1 - t) * 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingsPainter old) => old.active != active || old.center != center;
}
