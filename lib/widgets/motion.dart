// Small motion helpers.
//  - Reveal: a piece of a screen rises, settles and fades in, a beat after the one
//    above it. Plays once per app launch for each key, never on return visits,
//    and not at all when the phone asks for reduced motion.
//  - CountUp: runs a builder from 0 to 1 (numbers counting up), on the same
//    terms: once per launch, starting when its tab shows.
//  - Pressable: shrinks a little under the finger and ticks the haptics.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class Reveal extends StatefulWidget {
  /// Same key = plays once per launch (e.g. 'home-card').
  final String once;

  /// Position in the cascade; each step waits a further 70 ms.
  final int order;
  final Widget child;
  const Reveal({super.key, required this.once, required this.order, required this.child});

  static final Set<String> _played = {};

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  static const _move = 640; // ms

  // The wait for its turn is part of the animation, so nothing is left
  // pending if the widget goes away first.
  late final int _wait = 70 * widget.order;
  late final double _from = _wait / (_wait + _move);
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: _wait + _move));

  // Quick to start, long and soft to land.
  late final Animation<double> _rise =
      CurvedAnimation(parent: _c, curve: Interval(_from, 1, curve: const Cubic(0.16, 1, 0.3, 1)));
  late final Animation<double> _fade =
      CurvedAnimation(parent: _c, curve: Interval(_from, _from + (1 - _from) * 0.55, curve: Curves.easeOut));
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    if (Reveal._played.contains(widget.once) || MediaQuery.of(context).disableAnimations) {
      _scheduled = true;
      _c.value = 1;
      return;
    }
    // Tabs are built before they're shown; start the beat when this one is.
    if (!TickerMode.valuesOf(context).enabled) return;
    _scheduled = true;
    Reveal._played.add(widget.once);
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The fade and the move are both done at paint time: the child is built
    // once, not on every frame.
    return FadeTransition(
      opacity: _fade,
      child: AnimatedBuilder(
        animation: _rise,
        builder: (_, child) {
          final left = 1 - _rise.value;
          return Transform.translate(
            offset: Offset(0, left * 22),
            child: Transform.scale(scale: 1 - left * 0.015, alignment: Alignment.topCenter, child: child),
          );
        },
        child: widget.child,
      ),
    );
  }
}

class CountUp extends StatefulWidget {
  /// Same key = plays once per launch (e.g. 'card-totals').
  final String once;
  final Duration duration;
  final Widget Function(BuildContext context, double t) builder;
  const CountUp({
    super.key,
    required this.once,
    required this.builder,
    this.duration = const Duration(milliseconds: 1100),
  });

  static final Set<String> _played = {};

  @override
  State<CountUp> createState() => _CountUpState();
}

class _CountUpState extends State<CountUp> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    if (CountUp._played.contains(widget.once) || MediaQuery.of(context).disableAnimations) {
      _scheduled = true;
      _c.value = 1;
      return;
    }
    // A hidden tab's clock still runs; counting then would finish unseen.
    if (!TickerMode.valuesOf(context).enabled) return;
    _scheduled = true;
    CountUp._played.add(widget.once);
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedBuilder(animation: _t, builder: (context, _) => widget.builder(context, _t.value));
}

class Pressable extends StatefulWidget {
  final Widget child;
  const Pressable({super.key, required this.child});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    setState(() => _down = down);
    if (down) HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      // Its whole box responds, even where the child has no hit area.
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.95 : 1,
        duration: Duration(milliseconds: _down ? 90 : 260),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
