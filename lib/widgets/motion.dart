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

/// Holds motion back while something covers the screen, such as the splash
/// screen: what's built under it waits, then plays when it's [release]d.
class MotionHold extends ChangeNotifier {
  MotionHold([this._isHeld = true]);

  bool _isHeld;
  bool get isHeld => _isHeld;

  void release() {
    if (!_isHeld) return;
    _isHeld = false;
    notifyListeners();
  }
}

/// Plays a tab's motion again each time it's shown, as a kept tab doesn't
/// build again.
class MotionReplay extends ChangeNotifier {
  int _count = 0;
  int get count => _count;

  void replay() {
    _count++;
    notifyListeners();
  }
}

/// Puts [hold] over [child].
class MotionHoldScope extends InheritedNotifier<MotionHold> {
  const MotionHoldScope({
    super.key,
    required MotionHold hold,
    required super.child,
  }) : super(notifier: hold);
}

/// Puts [replay] over [child].
class MotionReplayScope extends InheritedNotifier<MotionReplay> {
  const MotionReplayScope({
    super.key,
    required MotionReplay replay,
    required super.child,
  }) : super(notifier: replay);
}

/// Runs from 0 to 1 when it first shows, [order] beats after the first, and
/// gives [builder] the value. It waits while a [MotionHold] above it is
/// held, and plays again when a [MotionReplay] above it says so. With
/// animations off, it's 1 straight away.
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
  bool _waiting = false;
  int _replays = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    final held =
        context
            .dependOnInheritedWidgetOfExactType<MotionHoldScope>()
            ?.notifier
            ?.isHeld ??
        false;
    final replays =
        context
            .dependOnInheritedWidgetOfExactType<MotionReplayScope>()
            ?.notifier
            ?.count ??
        0;
    if (still) {
      _started = true;
      _waiting = false;
      _replays = replays;
      _controller.value = 1;
      return;
    }
    if (!_started) {
      _started = true;
      _replays = replays;
      if (held) {
        _waiting = true;
      } else {
        _controller.forward();
      }
      return;
    }
    if (_waiting && !held) {
      _waiting = false;
      _controller.forward(from: 0);
    } else if (replays != _replays) {
      _replays = replays;
      if (!held) _controller.forward(from: 0);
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

/// How long a pressed control takes to settle, and to come back.
const Duration pressDuration = Duration(milliseconds: 120);

/// How long a changed figure or a section coming and going takes in place.
const Duration settleDuration = Duration(milliseconds: 180);

/// [builder]'s control settling to [scale] under a finger, and back when it
/// lets go, or when the touch turns into a scroll or a swipe. [builder] gets
/// what to give its [InkWell]'s `onHighlightChanged`, which says both. With
/// animations off, nothing scales.
class PressScale extends StatefulWidget {
  const PressScale({super.key, this.scale = 0.98, required this.builder});

  final double scale;
  final Widget Function(ValueChanged<bool> onHighlightChanged) builder;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _isPressed = false;

  void _press(bool isPressed) {
    if (isPressed != _isPressed) setState(() => _isPressed = isPressed);
  }

  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale: _isPressed && !isStill ? widget.scale : 1,
      duration: pressDuration,
      curve: Curves.easeOutCubic,
      child: widget.builder(_press),
    );
  }
}

/// [text], drawn by [draw], fading into its new value when it changes, in
/// place, held at [alignment]. With animations off, it changes at once.
class FigureSwap extends StatelessWidget {
  const FigureSwap({
    super.key,
    required this.text,
    required this.draw,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final Widget Function(String text) draw;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? draw(text)
      : AnimatedSwitcher(
          duration: settleDuration,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeOut,
          layoutBuilder: (current, previous) =>
              Stack(alignment: alignment, children: [...previous, ?current]),
          child: KeyedSubtree(key: ValueKey(text), child: draw(text)),
        );
}

/// A section that comes and goes with the data: it fades in and the space
/// it takes opens, rather than appearing at once, and the other way when it
/// goes. Nothing when [child] is null. With animations off, it's at once.
class Settle extends StatelessWidget {
  const Settle({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child ?? const SizedBox.shrink();
    }
    const duration = settleDuration;
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeOut,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        child: child ?? const SizedBox(width: double.infinity),
      ),
    );
  }
}
