import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// Running spending through a month as a line, with the month before as a
/// dashed grey line over the same days. It draws only what happened: no
/// forecast past today.
class PaceChart extends StatelessWidget {
  const PaceChart({
    super.key,
    required this.current,
    required this.previous,
    required this.days,
    required this.previousLabel,
    required this.semanticsLabel,
    this.markLast = false,
  });

  /// Running totals, one per day from the 1st, up to today or the month end.
  final List<int> current;

  /// The month before's running totals, one per day, or null.
  final List<int>? previous;

  /// Days in the month shown.
  final int days;
  final String previousLabel;

  /// What a screen reader says instead of the chart.
  final String semanticsLabel;

  /// Puts a dot on the last day drawn: today, in the current month.
  final bool markLast;

  @override
  Widget build(BuildContext context) {
    final axis = RangaText.caption.copyWith(color: RangaColors.tertiaryText);
    final span = math.max(days, previous?.length ?? 0);
    return Semantics(
      container: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 128,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PacePainter(
                  current: current,
                  previous: previous,
                  span: span,
                  markLast: markLast,
                  line: RangaColors.primary,
                  compare: RangaColors.tertiaryText,
                  ground: RangaColors.border,
                ),
              ),
            ),
          ),
          const SizedBox(height: RangaSpacing.fine),
          Row(
            children: [
              Text('1', style: axis),
              const Spacer(),
              Text('$span', style: axis),
            ],
          ),
          const SizedBox(height: RangaSpacing.base),
          Wrap(
            spacing: RangaSpacing.screen,
            runSpacing: RangaSpacing.fine,
            children: [
              _Key(label: 'This month', color: RangaColors.primary),
              if (previous != null)
                _Key(
                  label: previousLabel,
                  color: RangaColors.tertiaryText,
                  isDashed: true,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.color, this.isDashed = false});

  final String label;
  final Color color;
  final bool isDashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Dashed or solid, as on the chart, so colour isn't all that tells
        // the lines apart.
        SizedBox(
          width: 18,
          height: 8,
          child: CustomPaint(
            painter: _SwatchPainter(color: color, isDashed: isDashed),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: RangaText.caption)),
      ],
    );
  }
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter({required this.color, required this.isDashed});

  final Color color;
  final bool isDashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!isDashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 4, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SwatchPainter old) =>
      old.color != color || old.isDashed != isDashed;
}

class _PacePainter extends CustomPainter {
  const _PacePainter({
    required this.current,
    required this.previous,
    required this.span,
    required this.markLast,
    required this.line,
    required this.compare,
    required this.ground,
  });

  final List<int> current;
  final List<int>? previous;
  final int span;
  final bool markLast;
  final Color line;
  final Color compare;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [...current, ...?previous];
    final top = math.max(values.fold(0, math.max), 1);
    final bottom = math.min(values.fold(0, math.min), 0);
    Offset at(int index, int value) => Offset(
      span <= 1 ? 0 : size.width * index / (span - 1),
      size.height - size.height * (value - bottom) / (top - bottom),
    );
    final zero = at(0, 0).dy;
    canvas.drawLine(
      Offset(0, zero),
      Offset(size.width, zero),
      Paint()
        ..color = ground
        ..strokeWidth = 1,
    );
    Path pathOf(List<int> points) {
      final path = Path()..moveTo(at(0, points[0]).dx, at(0, points[0]).dy);
      for (var index = 1; index < points.length; index++) {
        final point = at(index, points[index]);
        path.lineTo(point.dx, point.dy);
      }
      return path;
    }

    if (previous case final before? when before.isNotEmpty) {
      final paint = Paint()
        ..color = compare
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final metric in pathOf(before).computeMetrics()) {
        for (var distance = 0.0; distance < metric.length; distance += 9) {
          canvas.drawPath(
            metric.extractPath(distance, math.min(distance + 5, metric.length)),
            paint,
          );
        }
      }
    }
    if (current.isEmpty) return;
    canvas.drawPath(
      pathOf(current),
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = ui.StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    if (markLast) {
      canvas.drawCircle(
        at(current.length - 1, current.last),
        4,
        Paint()..color = line,
      );
    }
  }

  @override
  bool shouldRepaint(_PacePainter old) =>
      old.span != span ||
      old.markLast != markLast ||
      old.line != line ||
      old.compare != compare ||
      old.ground != ground ||
      !_same(old.current, current) ||
      !_same(old.previous, previous);

  static bool _same(List<int>? a, List<int>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
