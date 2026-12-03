import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';
import '../widgets/tunga_wordmark.dart';

/// The splash animation's cream, which the native splash's background is
/// close enough to that one follows the other without a jump. In the dark
/// theme, it's the app's own dark background, as the native splash's is.
const Color splashCream = Color(0xFFFBF7ED);

Color get _ground => TungaColors.isDark ? TungaColors.background : splashCream;

/// Lines, and the fill inside them: a deep green on cream, a light one on
/// dark.
Color get _ink =>
    TungaColors.isDark ? const Color(0xFF6FD0A3) : const Color(0xFF1E7A4F);
Color get _tint =>
    TungaColors.isDark ? const Color(0xFF1E3A2E) : const Color(0xFFD6ECDD);

/// How long the animation runs, after which the wordmark stays.
const Duration splashAnimationLength = Duration(milliseconds: 1600);

/// Money things drift in around a dashed circle, the wordmark writes itself
/// out, a card pops in with a spark, then the rest fades and the wordmark
/// stays. Drawn rather than played, so it's sharp on any screen and moves at
/// the screen's own rate.
class TungaSplashAnimation extends StatefulWidget {
  const TungaSplashAnimation({super.key, this.onDone});

  /// Told once the animation has finished.
  final VoidCallback? onDone;

  @override
  State<TungaSplashAnimation> createState() => _TungaSplashAnimationState();
}

class _TungaSplashAnimationState extends State<TungaSplashAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: splashAnimationLength)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) widget.onDone?.call();
        })
        ..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _ground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side =
              math.min(constraints.maxWidth, constraints.maxHeight) * 0.86;
          return Center(
            child: SizedBox.square(
              dimension: side,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _controller.value;
                  final reveal = Curves.easeInOutCubic.transform(
                    _span(t, 450, 950),
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      ExcludeSemantics(
                        child: CustomPaint(painter: _ScenePainter(t)),
                      ),
                      if (reveal > 0)
                        Center(
                          child: Transform.scale(
                            scale: 0.96 + 0.04 * reveal,
                            // Written out left to right, fading up as it
                            // starts.
                            child: Opacity(
                              opacity: (reveal * 4).clamp(0.0, 1.0),
                              child: ClipRect(
                                clipper: _RevealClipper(reveal),
                                child: TungaWordmark(width: side * 0.57),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Shows the left [fraction] of its child.
class _RevealClipper extends CustomClipper<Rect> {
  const _RevealClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_RevealClipper old) => old.fraction != fraction;
}

/// How far through the stretch from [fromMs] to [toMs] the animation is,
/// from 0 to 1.
double _span(double t, double fromMs, double toMs) {
  final ms = t * splashAnimationLength.inMilliseconds;
  return ((ms - fromMs) / (toMs - fromMs)).clamp(0.0, 1.0);
}

typedef _Draw = void Function(Canvas canvas, double size);

class _Thing {
  const _Thing(this.x, this.y, this.startMs, this.turn, this.phase, this.draw);

  final double x;
  final double y;
  final double startMs;
  final double turn;
  final double phase;
  final _Draw draw;
}

final List<_Thing> _things = [
  _Thing(0.215, 0.29, 120, -0.15, 0.0, _coin),
  _Thing(0.765, 0.67, 170, 0.0, 1.7, _arrow),
  _Thing(0.755, 0.27, 300, 0.12, 3.1, _note),
  _Thing(0.24, 0.66, 350, -0.1, 4.4, _receipt),
  _Thing(0.48, 0.76, 860, 0.06, 2.3, _card),
];

class _ScenePainter extends CustomPainter {
  const _ScenePainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    final fade = 1 - Curves.easeIn.transform(_span(t, 1150, 1450));
    if (fade <= 0) return;

    _circle(canvas, side, fade);
    _spark(canvas, side, fade);

    for (final thing in _things) {
      final appear = _span(t, thing.startMs, thing.startMs + 300);
      if (appear <= 0) continue;
      final scale = Curves.easeOutBack.transform(appear);
      final opacity = _span(t, thing.startMs, thing.startMs + 180) * fade;
      // A gentle bob, each in its own time.
      final bob = math.sin(t * math.pi * 2 * 0.9 + thing.phase) * side * 0.006;
      canvas.save();
      canvas.translate(thing.x * side, thing.y * side + bob);
      canvas.rotate(thing.turn);
      canvas.scale(0.6 + 0.4 * scale);
      canvas.saveLayer(
        null,
        Paint()..color = Colors.white.withValues(alpha: opacity),
      );
      thing.draw(canvas, side * 0.12);
      canvas.restore();
      canvas.restore();
    }
  }

  /// The dashed circle, traced round from the top.
  void _circle(Canvas canvas, double side, double fade) {
    final progress = Curves.easeOutCubic.transform(_span(t, 280, 760));
    if (progress <= 0) return;
    final oval = Rect.fromCenter(
      center: Offset(side / 2, side / 2),
      width: side * 0.80,
      height: side * 0.70,
    );
    final metric = (Path()..addOval(oval)).computeMetrics().first;
    final paint = Paint()
      ..color = _ink.withValues(alpha: 0.45 * fade)
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.006
      ..strokeCap = StrokeCap.round;
    final dash = side * 0.035;
    final gap = side * 0.03;
    final end = metric.length * progress;
    for (var at = 0.0; at < end; at += dash + gap) {
      canvas.drawPath(metric.extractPath(at, math.min(at + dash, end)), paint);
    }
  }

  /// A burst of short rays above and below the wordmark as the card lands.
  void _spark(Canvas canvas, double side, double fade) {
    final p = _span(t, 880, 1180);
    if (p <= 0 || p >= 1) return;
    final paint = Paint()
      ..color = _ink.withValues(alpha: math.sin(p * math.pi) * fade)
      ..strokeWidth = side * 0.008
      ..strokeCap = StrokeCap.round;
    // Clear of the word: a narrow fan above it and one below.
    final centre = Offset(side * 0.5, side * 0.5);
    for (var ray = 0; ray < 5; ray++) {
      final angle = -math.pi / 2 + (ray - 2) * 0.3;
      for (final flip in [1.0, -1.0]) {
        final direction = Offset(math.cos(angle), math.sin(angle) * flip);
        final inner = centre + direction * side * (0.14 + 0.03 * p);
        final outer = centre + direction * side * (0.17 + 0.05 * p);
        canvas.drawLine(inner, outer, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.t != t;
}

Paint _stroke(double size) => Paint()
  ..color = _ink
  ..style = PaintingStyle.stroke
  ..strokeWidth = size * 0.075
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

Paint get _fill => Paint()..color = _tint;

/// A coin on its side, with a glint.
void _coin(Canvas canvas, double s) {
  final stroke = _stroke(s);
  final bottom = Rect.fromCenter(
    center: Offset(0, s * 0.1),
    width: s,
    height: s * 0.6,
  );
  final top = bottom.shift(Offset(0, -s * 0.2));
  canvas.drawOval(bottom, _fill);
  canvas.drawOval(bottom, stroke);
  canvas.drawRect(
    Rect.fromLTRB(top.left, top.center.dy, top.right, bottom.center.dy),
    _fill,
  );
  canvas.drawLine(
    Offset(top.left, top.center.dy),
    Offset(bottom.left, bottom.center.dy),
    stroke,
  );
  canvas.drawLine(
    Offset(top.right, top.center.dy),
    Offset(bottom.right, bottom.center.dy),
    stroke,
  );
  canvas.drawOval(top, _fill);
  canvas.drawOval(top, stroke);
  for (final (from, to) in [
    (Offset(s * 0.48, -s * 0.5), Offset(s * 0.58, -s * 0.7)),
    (Offset(s * 0.68, -s * 0.38), Offset(s * 0.86, -s * 0.48)),
  ]) {
    canvas.drawLine(from, to, stroke);
  }
}

/// A banknote.
void _note(Canvas canvas, double s) {
  final stroke = _stroke(s);
  final body = RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset.zero, width: s * 1.35, height: s * 0.78),
    Radius.circular(s * 0.1),
  );
  canvas.drawRRect(body, _fill);
  canvas.drawRRect(body, stroke);
  canvas.drawCircle(Offset.zero, s * 0.15, Paint()..color = _ink);
  for (final x in [-0.46, 0.46]) {
    canvas.drawCircle(Offset(s * x, 0), s * 0.045, Paint()..color = _ink);
  }
}

/// A receipt with a torn edge.
void _receipt(Canvas canvas, double s) {
  final stroke = _stroke(s);
  final w = s * 0.78;
  final h = s * 1.05;
  final path = Path()
    ..moveTo(-w / 2, -h / 2)
    ..lineTo(w / 2, -h / 2)
    ..lineTo(w / 2, h / 2);
  const teeth = 4;
  for (var i = 1; i <= teeth * 2; i++) {
    final x = w / 2 - w * i / (teeth * 2);
    final y = h / 2 - (i.isOdd ? s * 0.1 : 0);
    path.lineTo(x, y);
  }
  path.close();
  canvas.drawPath(path, _fill);
  canvas.drawPath(path, stroke);
  for (final (y, length) in [(-0.26, 0.42), (-0.06, 0.42), (0.14, 0.28)]) {
    canvas.drawLine(
      Offset(-w * 0.28, s * y),
      Offset(-w * 0.28 + s * length, s * y),
      stroke,
    );
  }
}

/// A bank card.
void _card(Canvas canvas, double s) {
  final stroke = _stroke(s);
  final body = RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset.zero, width: s * 1.3, height: s * 0.85),
    Radius.circular(s * 0.12),
  );
  canvas.drawRRect(body, _fill);
  canvas.drawRRect(body, stroke);
  canvas.drawLine(
    Offset(-s * 0.65, -s * 0.12),
    Offset(s * 0.65, -s * 0.12),
    stroke,
  );
  canvas.drawLine(
    Offset(-s * 0.42, s * 0.2),
    Offset(-s * 0.12, s * 0.2),
    stroke,
  );
  canvas.drawCircle(Offset(s * 0.38, s * 0.2), s * 0.08, Paint()..color = _ink);
}

/// A paper plane on its way, with speed lines.
void _arrow(Canvas canvas, double s) {
  final head = Path()
    ..moveTo(s * 0.5, -s * 0.45)
    ..lineTo(-s * 0.35, -s * 0.02)
    ..lineTo(s * 0.0, s * 0.08)
    ..lineTo(s * 0.12, s * 0.45)
    ..close();
  canvas.drawPath(head, Paint()..color = _ink);
  final stroke = _stroke(s);
  for (final (from, to) in [
    (Offset(-s * 0.62, s * 0.26), Offset(-s * 0.3, s * 0.18)),
    (Offset(-s * 0.55, s * 0.46), Offset(-s * 0.28, s * 0.39)),
  ]) {
    canvas.drawLine(from, to, stroke..color = _ink.withValues(alpha: 0.7));
  }
}
