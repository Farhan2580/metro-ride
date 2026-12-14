// The rider's metro card drawn as a card: a sky
// over Dhaka (Shaheed Minar, Smriti Soudho) with a train arriving on the
// elevated line. Original drawing in code: no logos, seals or company names.
//
// The sky follows the clock (morning, day, evening, night). Touching the card
// tilts it in 3D with the layers moving at different depths; tapping turns it
// over; a long press steps through the four skies.

import 'dart:math' as math;
import 'dart:ui' show FontFeature, lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../services/app_store.dart';
import '../services/date_text.dart';

const _flagRed = Color(0xFFE4503B);
const _flagGreen = Color(0xFF16894E);

/// ISO ID-1 card proportions (85.6 x 54 mm), the size of a real metro card.
const double cardAspect = 85.6 / 54;

enum SkyMood { morning, day, evening, night }

SkyMood moodAt(DateTime t) {
  final h = t.hour;
  if (h >= 5 && h < 10) return SkyMood.morning;
  if (h >= 10 && h < 16) return SkyMood.day;
  if (h >= 16 && h < 19) return SkyMood.evening;
  return SkyMood.night;
}

class _Sky {
  final List<Color> gradient;
  final Color glow;
  final Offset glowAt; // as a fraction of the card
  final Color cloud;
  final double lineAlpha;
  const _Sky(this.gradient, this.glow, this.glowAt, this.cloud, this.lineAlpha);

  static const of = {
    SkyMood.morning: _Sky(
        [Color(0xFF2B6CC9), Color(0xFF6FA8E8), Color(0xFFFFC9A0)],
        Color(0x66FFE3C4),
        Offset(0.86, 0.30),
        Color(0x38FFF1E6),
        0.62),
    SkyMood.day: _Sky([Color(0xFF1B5FC6), Color(0xFF2E86DE), Color(0xFF7CC4F4)],
        Color(0x55FFFFFF), Offset(0.84, 0.14), Color(0x30FFFFFF), 0.60),
    SkyMood.evening: _Sky(
        [Color(0xFF2E2A78), Color(0xFFA2477E), Color(0xFFF29A5B)],
        Color(0x77FFC27A),
        Offset(0.88, 0.62),
        Color(0x30FFD7C2),
        0.55),
    SkyMood.night: _Sky(
        [Color(0xFF08142F), Color(0xFF13295C), Color(0xFF22427F)],
        Color(0x22A9C4FF),
        Offset(0.84, 0.18),
        Color(0x12FFFFFF),
        0.42),
  };
}

/// What the back of the card says, worked out from the saved scans.
List<(String, String)> cardBackFacts(CardReading c) {
  final store = AppStore.instance;
  final t = c.readAt;
  final now = DateTime.now();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final clock =
      '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  final sameDay =
      t.year == now.year && t.month == now.month && t.day == now.day;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final days = store.ridingDaysLeft();
  final lasts = days == null
      ? 'Not known yet'
      : days < 1
          ? 'Less than a day'
          : 'About ${days.floor()} ${days.floor() == 1 ? 'day' : 'days'} of riding';
  return [
    (
      'Last read',
      sameDay ? 'Today, $clock' : '${t.day} ${months[t.month - 1]}, $clock'
    ),
    ('Scans saved', '${store.readingsFor(c.cardId).length}'),
    ('Balance lasts', lasts),
  ];
}

class MetroCard extends StatefulWidget {
  final CardReading? card;

  /// False draws only the picture (for the small card in the scan sheet).
  final bool showDetails;

  /// Shown on the back; null means the card doesn't turn over.
  final List<(String, String)>? backFacts;

  /// Null follows the clock.
  final SkyMood? mood;

  const MetroCard(
      {super.key,
      this.card,
      this.showDetails = true,
      this.backFacts,
      this.mood});

  @override
  State<MetroCard> createState() => _MetroCardState();
}

class _MetroCardState extends State<MetroCard> with TickerProviderStateMixin {
  // One orchestrated moment: the train pulls in, then light sweeps the card.
  late final AnimationController _intro = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2300));
  late final Animation<double> _train = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0, 0.62, curve: Curves.easeOutCubic));
  late final Animation<double> _shine = CurvedAnimation(
      parent: _intro, curve: const Interval(0.6, 1, curve: Curves.easeInOut));

  late final AnimationController _flip = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  late final AnimationController _settle = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 700));

  final _tilt = ValueNotifier<Offset>(Offset.zero); // -1..1 on each axis
  final _glare = ValueNotifier<Offset?>(null);
  Offset _settleFrom = Offset.zero;
  Offset _downAt = Offset.zero;
  bool _tracking = false;
  SkyMood? _moodOverride;
  bool _started = false;

  bool get _interactive => widget.showDetails;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      _tilt.value = Offset.lerp(_settleFrom, Offset.zero,
          Curves.easeOutBack.transform(_settle.value))!;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.showDetails || MediaQuery.of(context).disableAnimations) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _flip.dispose();
    _settle.dispose();
    _tilt.dispose();
    _glare.dispose();
    super.dispose();
  }

  void _touch(Offset p, Size s, {bool down = false}) {
    if (down) {
      _downAt = p;
      _tracking = true;
    }
    if (!_tracking) return;
    // A mostly vertical move is the list scrolling, not the rider playing.
    if ((p.dy - _downAt.dy).abs() > 28) {
      _release();
      return;
    }
    _settle.stop();
    _tilt.value = Offset((p.dx / s.width * 2 - 1).clamp(-1.0, 1.0),
        (p.dy / s.height * 2 - 1).clamp(-1.0, 1.0));
    _glare.value = p;
  }

  void _release() {
    if (!_tracking) return;
    _tracking = false;
    _glare.value = null;
    _settleFrom = _tilt.value;
    _settle.forward(from: 0);
  }

  void _turn() {
    if (widget.backFacts == null || widget.card == null) return;
    HapticFeedback.selectionClick();
    _flip.value < 0.5 ? _flip.forward() : _flip.reverse();
  }

  void _nextMood() {
    HapticFeedback.mediumImpact();
    final now = _moodOverride ?? widget.mood ?? moodAt(DateTime.now());
    setState(() => _moodOverride =
        SkyMood.values[(now.index + 1) % SkyMood.values.length]);
  }

  @override
  Widget build(BuildContext context) {
    final mood = _moodOverride ?? widget.mood ?? moodAt(DateTime.now());
    final sky = _Sky.of[mood]!;
    final c = widget.card;
    // One clear sentence for screen readers instead of the drawing's parts.
    return Semantics(
      excludeSemantics: true,
      label: !widget.showDetails
          ? null
          : c == null
              ? 'No card read yet'
              : '${c.isDemo ? 'Demo card' : 'MRT Pass'} ending ${c.shortId}, balance Tk ${c.balance}',
      hint: widget.showDetails && widget.backFacts != null && c != null ? 'Double tap to turn the card over' : null,
      child: _art(context, mood, sky),
    );
  }

  Widget _art(BuildContext context, SkyMood mood, _Sky sky) {
    return AspectRatio(
      aspectRatio: cardAspect,
      child: LayoutBuilder(builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final w = size.width;
        final radius = BorderRadius.circular(w * 0.055);

        // Layers, far to near. Each paints once and is then only moved.
        final skyLayer =
            RepaintBoundary(child: CustomPaint(painter: _SkyPainter(mood)));
        final landmarks = RepaintBoundary(
            child: CustomPaint(painter: _LandmarkPainter(sky.lineAlpha)));
        final viaduct = RepaintBoundary(
            child: CustomPaint(painter: _ViaductPainter(sky.lineAlpha)));
        final train = RepaintBoundary(
            child: CustomPaint(
                painter: _TrainPainter(lit: mood == SkyMood.night)));
        final gradient = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomLeft,
              end: Alignment.topRight,
              colors: sky.gradient,
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
        );

        Widget face(bool back) => ClipRRect(
              borderRadius: radius,
              child: AnimatedBuilder(
                animation: Listenable.merge([_tilt, _glare, _intro]),
                builder: (context, _) {
                  final t = _tilt.value;
                  Widget depth(Widget child, double px) => Transform.translate(
                      offset: Offset(-t.dx * px, -t.dy * px * 0.6),
                      child: child);
                  final g = _glare.value;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      gradient,
                      depth(skyLayer, 10),
                      // The back keeps only the sky, so the words stay clear.
                      if (!back) ...[
                        depth(landmarks, 5),
                        depth(viaduct, 2),
                        depth(
                          Transform.translate(
                            offset: Offset(
                                lerpDouble(-0.46 * w, 0.50 * w, _train.value)!,
                                0),
                            child: train,
                          ),
                          2,
                        ),
                      ],
                      if (back) const ColoredBox(color: Color(0x6606122B)),
                      if (!back)
                        IgnorePointer(
                          child: Transform.translate(
                            offset: Offset((_shine.value * 2.4 - 1.2) * w, 0),
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment(-1, -0.5),
                                  end: Alignment(1, 0.5),
                                  colors: [
                                    Color(0x00FFFFFF),
                                    Color(0x38FFFFFF),
                                    Color(0x00FFFFFF)
                                  ],
                                  stops: [0.36, 0.5, 0.64],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (g != null)
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: Alignment(g.dx / size.width * 2 - 1,
                                    g.dy / size.height * 2 - 1),
                                radius: 0.9,
                                colors: const [
                                  Color(0x2EFFFFFF),
                                  Color(0x00FFFFFF)
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (widget.showDetails)
                        depth(
                          back
                              ? _CardBack(
                                  card: widget.card!,
                                  facts: widget.backFacts ?? const [],
                                  w: w)
                              : _CardText(card: widget.card, w: w),
                          -3,
                        ),
                    ],
                  );
                },
              ),
            );

        final card = AnimatedBuilder(
          animation: Listenable.merge([_tilt, _flip]),
          builder: (context, _) {
            final t = _tilt.value;
            final turn = Curves.easeInOutCubic.transform(_flip.value) * math.pi;
            final showBack = turn > math.pi / 2;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0011)
                ..rotateX(-t.dy * 0.14)
                ..rotateY(t.dx * 0.18 + turn),
              child: showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationY(math.pi),
                      child: face(true))
                  : face(false),
            );
          },
        );

        final shadowed = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                  color: sky.gradient.first.withValues(alpha: 0.32),
                  blurRadius: w * 0.07,
                  offset: Offset(0, w * 0.03)),
            ],
          ),
          child: card,
        );

        if (!_interactive) return shadowed;
        return Listener(
          onPointerDown: (e) => _touch(e.localPosition, size, down: true),
          onPointerMove: (e) => _touch(e.localPosition, size),
          onPointerUp: (_) => _release(),
          onPointerCancel: (_) => _release(),
          child: GestureDetector(
              onTap: _turn, onLongPress: _nextMood, child: shadowed),
        );
      }),
    );
  }
}

class _CardText extends StatelessWidget {
  final CardReading? card;
  final double w;
  const _CardText({required this.card, required this.w});

  @override
  Widget build(BuildContext context) {
    final c = card;
    final soft = Colors.white.withValues(alpha: 0.82);
    const tabular = [FontFeature.tabularFigures()];
    return Padding(
      padding: EdgeInsets.fromLTRB(w * 0.055, w * 0.045, w * 0.05, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                c == null
                    ? 'No card yet'
                    : (c.isDemo ? 'Demo card' : 'MRT Pass'),
                style: TextStyle(
                    color: soft,
                    fontSize: w * 0.038,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2),
              ),
              const Spacer(),
              Icon(Icons.contactless_outlined, color: soft, size: w * 0.07),
            ],
          ),
          Text.rich(
            TextSpan(children: [
              // Smaller dots: the font's bullets are heavy at full size.
              TextSpan(
                  text: '•••• ',
                  style: TextStyle(fontSize: w * 0.026, letterSpacing: 2)),
              TextSpan(text: c == null ? '••••' : c.shortId),
            ]),
            style: TextStyle(
                color: Colors.white,
                fontSize: w * 0.042,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.6,
                fontFeatures: tabular),
          ),
          SizedBox(height: w * 0.05),
          Text('Balance',
              style: TextStyle(
                  color: soft,
                  fontSize: w * 0.034,
                  fontWeight: FontWeight.w500)),
          _CountUp(
            value: c?.balance,
            style: TextStyle(
              color: Colors.white,
              fontSize: w * 0.105,
              fontWeight: FontWeight.w800,
              height: 1.1,
              letterSpacing: -0.5,
              fontFeatures: tabular,
            ),
          ),
          Text(c == null ? 'Tap your card to start' : 'Read ${_ago(c.readAt)}',
              style: TextStyle(
                  color: soft,
                  fontSize: w * 0.034,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} min ago';
    if (d.inDays < 1) return '${d.inHours} h ago';
    return d.inDays == 1 ? 'yesterday' : '${d.inDays} days ago';
  }
}

class _CardBack extends StatelessWidget {
  final CardReading card;
  final List<(String, String)> facts;
  final double w;
  const _CardBack({required this.card, required this.facts, required this.w});

  @override
  Widget build(BuildContext context) {
    final soft = Colors.white.withValues(alpha: 0.78);
    final grouped = groupedCardId(card.cardId);
    return Padding(
      padding: EdgeInsets.fromLTRB(w * 0.055, w * 0.045, w * 0.055, w * 0.04),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Card number',
              style: TextStyle(
                  color: soft,
                  fontSize: w * 0.034,
                  fontWeight: FontWeight.w500)),
          Text(
            grouped,
            style: TextStyle(
              color: Colors.white,
              fontSize: w * 0.05,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          SizedBox(height: w * 0.035),
          for (final (label, value) in facts)
            Padding(
              padding: EdgeInsets.only(bottom: w * 0.012),
              child: Row(
                children: [
                  SizedBox(
                    width: w * 0.3,
                    child: Text(label,
                        style: TextStyle(
                            color: soft,
                            fontSize: w * 0.034,
                            fontWeight: FontWeight.w500)),
                  ),
                  Expanded(
                    child: Text(value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: w * 0.036,
                            fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          const Spacer(),
          Align(
            alignment: Alignment.bottomRight,
            child: Text('Tap to turn back',
                style: TextStyle(color: soft, fontSize: w * 0.03)),
          ),
        ],
      ),
    );
  }
}

/// Counts from the old balance to the new one when a scan changes it.
class _CountUp extends StatelessWidget {
  final int? value;
  final TextStyle style;
  const _CountUp({required this.value, required this.style});

  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null) return Text('Tk —', style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: v.toDouble(), end: v.toDouble()),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (_, x, __) => Text('Tk ${x.round()}', style: style),
    );
  }
}

/// The farthest layer: the glow of the sun or moon, clouds, and stars at night.
class _SkyPainter extends CustomPainter {
  final SkyMood mood;
  const _SkyPainter(this.mood);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final sky = _Sky.of[mood]!;
    final glowCenter = Offset(w * sky.glowAt.dx, h * sky.glowAt.dy);
    canvas.drawCircle(
      glowCenter,
      w * 0.36,
      Paint()
        ..shader = RadialGradient(colors: [
          sky.glow,
          sky.glow.withValues(alpha: 0)
        ]).createShader(Rect.fromCircle(center: glowCenter, radius: w * 0.36)),
    );

    if (mood == SkyMood.night) {
      // Stars only on the right, away from the balance and card number.
      final rnd = math.Random(11);
      final star = Paint();
      for (var i = 0; i < 34; i++) {
        final p = Offset(
            w * (0.44 + rnd.nextDouble() * 0.56), rnd.nextDouble() * h * 0.62);
        star.color =
            Colors.white.withValues(alpha: 0.35 + rnd.nextDouble() * 0.55);
        canvas.drawCircle(p, 0.5 + rnd.nextDouble() * w * 0.0035, star);
      }
      // A crescent moon: a disc with a shifted disc cut away.
      final m = Offset(w * 0.62, h * 0.14),
          r = w * 0.045; // clear of the contactless mark
      final moon = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: m, radius: r)),
        Path()
          ..addOval(Rect.fromCircle(
              center: m + Offset(r * 0.55, -r * 0.25), radius: r * 0.95)),
      );
      canvas.drawPath(moon, Paint()..color = const Color(0xFFFFF1CF));
    }

    final cloud = Paint()
      ..color = sky.cloud
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.016);
    for (final r in [
      Rect.fromCenter(
          center: Offset(w * 0.60, h * 0.20),
          width: w * 0.34,
          height: h * 0.08),
      Rect.fromCenter(
          center: Offset(w * 0.92, h * 0.46),
          width: w * 0.24,
          height: h * 0.06),
      Rect.fromCenter(
          center: Offset(w * 0.34, h * 0.09),
          width: w * 0.24,
          height: h * 0.05),
    ]) {
      canvas.drawOval(r, cloud);
    }
  }

  @override
  bool shouldRepaint(covariant _SkyPainter old) => old.mood != mood;
}

/// Shaheed Minar and Smriti Soudho in white line.
class _LandmarkPainter extends CustomPainter {
  final double alpha;
  const _LandmarkPainter(this.alpha);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final base = h * 0.80;
    final line = Paint()
      ..color = Colors.white.withValues(alpha: alpha)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, w * 0.0042)
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final thin = Paint()
      ..color = Colors.white.withValues(alpha: alpha * 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, w * 0.003);

    // Smriti Soudho: layered triangular planes, the inner ones taller and brighter.
    final cx = w * 0.74;
    for (var i = 3; i >= 0; i--) {
      final apex = Offset(cx + (i.isOdd ? -1 : 1) * i * w * 0.006,
          base - h * (0.58 - i * 0.12));
      final half = w * (0.05 + i * 0.05);
      final plane = Path()
        ..moveTo(cx - half, base)
        ..lineTo(apex.dx, apex.dy)
        ..lineTo(cx + half, base)
        ..close();
      canvas.drawPath(
          plane,
          Paint()
            ..color = Colors.white
                .withValues(alpha: (0.10 + (3 - i) * 0.05) * alpha / 0.6));
      canvas.drawPath(plane, line);
    }
    canvas.drawLine(Offset(cx, base), Offset(cx, base - h * 0.58), thin);

    // Shaheed Minar: the sun behind a frame whose head bows forward.
    final sx = w * 0.50;
    final top = base - h * 0.34;
    final sun = Offset(sx + w * 0.012, top + h * 0.03);
    canvas.drawCircle(sun, w * 0.068, Paint()..color = const Color(0x40FFFFFF));
    canvas.drawCircle(
        sun, w * 0.062, Paint()..color = _flagRed.withValues(alpha: 0.92));
    final frame = Path()
      ..moveTo(sx - w * 0.03, base)
      ..lineTo(sx - w * 0.03, top)
      ..lineTo(sx - w * 0.012, top - h * 0.07)
      ..lineTo(sx + w * 0.05, top - h * 0.085)
      ..lineTo(sx + w * 0.03, top)
      ..lineTo(sx + w * 0.03, base);
    canvas.drawPath(frame, line);
    for (var k = 1; k <= 3; k++) {
      final x = sx - w * 0.03 + k * w * 0.015;
      canvas.drawLine(Offset(x, base), Offset(x, top + h * 0.02), thin);
    }
    for (final d in [-1.0, 1.0]) {
      for (final (off, tall) in [(0.062, 0.24), (0.088, 0.17)]) {
        final x = sx + d * w * off;
        canvas.drawLine(Offset(x, base), Offset(x, base - h * tall), line);
        canvas.drawLine(Offset(x + d * w * 0.009, base),
            Offset(x + d * w * 0.009, base - h * tall), line);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LandmarkPainter old) => old.alpha != alpha;
}

/// The elevated line's deck and piers, a little wider than the card so the
/// edges never show when the layers shift.
class _ViaductPainter extends CustomPainter {
  final double alpha;
  const _ViaductPainter(this.alpha);

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final base = h * 0.80;
    canvas.drawRect(Rect.fromLTRB(-w * 0.05, base, w * 1.05, base + h * 0.035),
        Paint()..color = const Color(0x55FFFFFF));
    canvas.drawLine(
      Offset(-w * 0.05, base),
      Offset(w * 1.05, base),
      Paint()
        ..color = Colors.white.withValues(alpha: alpha)
        ..strokeWidth = math.max(1.0, w * 0.0042),
    );
    final pier = Paint()..color = const Color(0x2EFFFFFF);
    for (var x = w * 0.07; x < w * 1.05; x += w * 0.17) {
      canvas.drawRect(
          Rect.fromLTWH(x - w * 0.012, base + h * 0.035, w * 0.052, h * 0.02),
          pier);
      canvas.drawRect(
          Rect.fromLTWH(x, base + h * 0.035, w * 0.028, h * 0.2), pier);
    }
  }

  @override
  bool shouldRepaint(covariant _ViaductPainter old) => old.alpha != alpha;
}

/// A three-car train standing on the deck, drawn from the left edge.
/// At night its windows are lit.
class _TrainPainter extends CustomPainter {
  final bool lit;
  const _TrainPainter({required this.lit});

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final bottom = h * 0.80 - h * 0.006;
    final carH = h * 0.085, carW = w * 0.135, gap = w * 0.006;
    final body = Paint()
      ..color = lit ? const Color(0xFFDCE3EE) : const Color(0xF5FFFFFF);
    final glass = Paint()
      ..color = lit ? const Color(0xFFFFD66B) : const Color(0xFF3F8EDB);
    final glow = Paint()
      ..color = const Color(0x88FFC94D)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, carH * 0.35);
    final red = Paint()..color = _flagRed;
    final green = Paint()..color = _flagGreen;
    for (var i = 0; i < 3; i++) {
      final left = i * (carW + gap);
      final front = i == 2;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, bottom - carH, carW, carH),
          topLeft: Radius.circular(carH * 0.25),
          bottomLeft: Radius.circular(carH * 0.12),
          topRight: Radius.circular(carH * (front ? 0.8 : 0.25)),
          bottomRight: Radius.circular(carH * 0.12),
        ),
        body,
      );
      final wy = bottom - carH * 0.8, wh = carH * 0.3;
      for (var k = 0; k < (front ? 3 : 4); k++) {
        final r = RRect.fromRectAndRadius(
            Rect.fromLTWH(
                left + carW * 0.08 + k * carW * 0.215, wy, carW * 0.15, wh),
            Radius.circular(wh * 0.3));
        if (lit) canvas.drawRRect(r.inflate(carH * 0.08), glow);
        canvas.drawRRect(r, glass);
      }
      final stripeW = carW - carH * (front ? 0.55 : 0.2);
      canvas.drawRect(
          Rect.fromLTWH(
              left + carH * 0.1, bottom - carH * 0.38, stripeW, carH * 0.1),
          red);
      canvas.drawRect(
          Rect.fromLTWH(
              left + carH * 0.1, bottom - carH * 0.24, stripeW, carH * 0.1),
          green);
    }
  }

  @override
  bool shouldRepaint(covariant _TrainPainter old) => old.lit != lit;
}
