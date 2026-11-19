import 'dart:math' as math;

import 'package:flutter/material.dart';

/// How long a section takes to come in, and how far apart sections start.
const Duration _reveal = Duration(milliseconds: 420);
const Duration _stagger = Duration(milliseconds: 70);

/// How long a chart takes to grow or draw.
const Duration _grow = Duration(milliseconds: 750);

/// The most sections staggered: later ones come in with the last of these,
/// so a long page doesn't keep arriving.
const int _maxOrder = 6;

/// Runs once from 0 to 1 when it first shows, [order] beats after the first,
/// and gives [builder] the value. With animations off, it's 1 straight away.
class Grow extends StatefulWidget {
  const Grow({
    super.key,
    required this.builder,
    this.order = 0,
    this.duration = _grow,
    this.curve = Curves.easeOutCubic,
  });

  final Widget Function(BuildContext context, double t) builder;
  final int order;
  final Duration duration;
  final Curve curve;

  @override
  State<Grow> createState() => _GrowState();
}

class _GrowState extends State<Grow> with SingleTickerProviderStateMixin {
  late final Duration _delay = _stagger * math.min(widget.order, _maxOrder);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _delay + widget.duration,
  );
  late final Animation<double> _value = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      _delay.inMicroseconds / (_delay + widget.duration).inMicroseconds,
      1,
      curve: widget.curve,
    ),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _value,
    builder: (context, _) => widget.builder(context, _value.value),
  );
}

/// [child] rising a little and fading in when it first shows, [order] beats
/// after the first section.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child, this.order = 0});

  final Widget child;
  final int order;

  @override
  Widget build(BuildContext context) => Grow(
    order: order,
    duration: _reveal,
    builder: (context, t) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
    ),
  );
}

/// A figure counting up from nothing to [value], written by [format].
class CountUp extends StatelessWidget {
  const CountUp({
    super.key,
    required this.value,
    required this.format,
    this.order = 0,
  });

  final int value;
  final Widget Function(int shown) format;
  final int order;

  @override
  Widget build(BuildContext context) => Grow(
    order: order,
    duration: const Duration(milliseconds: 650),
    builder: (context, t) => format((value * t).round()),
  );
}

/// [children] coming in one after another, each a beat after the last.
/// Spacing comes as it is, and a list longer than the stagger arrives with
/// its last beat.
List<Widget> staggered(List<Widget> children) {
  var order = 0;
  return [
    for (final child in children)
      child is SizedBox || child is Divider
          ? child
          : Reveal(order: order++, child: child),
  ];
}
