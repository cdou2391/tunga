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
    required this.currentLabel,
    required this.previousLabel,
    required this.startLabel,
    required this.endLabel,
    required this.semanticsLabel,
    this.showsToday = false,
    this.note,
    this.progress = 1,
  });

  /// How much of the lines is drawn, from 0 to 1, as they draw themselves in.
  final double progress;

  /// Running totals, one per day from the 1st, up to today or the month end.
  final List<int> current;

  /// The month before's running totals, one per day, or null.
  final List<int>? previous;

  /// Days in the month shown.
  final int days;
  final String currentLabel;
  final String previousLabel;

  /// Under the axis, such as `1 Nov` and `30 Nov`.
  final String startLabel;
  final String endLabel;

  /// What a screen reader says instead of the chart.
  final String semanticsLabel;

  /// Marks the last day drawn as today, with a dot and a dotted line.
  final bool showsToday;

  /// A word on the line, such as the category of the biggest day: the day,
  /// counted from 0, and the word.
  final (int, String)? note;

  @override
  Widget build(BuildContext context) {
    final axis = RangaText.caption.copyWith(color: RangaColors.secondaryText);
    final span = math.max(days, previous?.length ?? 0);
    final todayAt = span <= 1 ? 0.0 : (current.length - 1) / (span - 1);
    return Semantics(
      container: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 200,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PacePainter(
                  current: current,
                  previous: previous,
                  span: span,
                  showsToday: showsToday,
                  note: note,
                  progress: progress,
                  noteStyle: axis,
                  line: RangaColors.primary,
                  compare: RangaColors.secondaryText,
                  ground: RangaColors.border,
                ),
              ),
            ),
          ),
          const SizedBox(height: RangaSpacing.base),
          // "Today" sits under its line unless it would crowd an end.
          LayoutBuilder(
            builder: (context, constraints) {
              final showsTodayLabel =
                  showsToday && todayAt > 0.2 && todayAt < 0.8;
              return SizedBox(
                height: MediaQuery.textScalerOf(context).scale(18),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(startLabel, style: axis),
                    ),
                    if (showsTodayLabel)
                      Align(
                        alignment: Alignment(todayAt * 2 - 1, 0),
                        child: Text('Today', style: axis),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(endLabel, style: axis),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: RangaSpacing.base + 4),
          Wrap(
            spacing: RangaSpacing.screen + 4,
            runSpacing: RangaSpacing.fine,
            children: [
              _Key(label: currentLabel, color: RangaColors.primary),
              if (previous != null)
                _Key(
                  label: previousLabel,
                  color: RangaColors.secondaryText,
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
          width: 20,
          height: 8,
          child: CustomPaint(
            painter: _SwatchPainter(color: color, isDashed: isDashed),
          ),
        ),
        const SizedBox(width: RangaSpacing.base),
        Flexible(
          child: Text(
            label,
            style: RangaText.bodySmall.copyWith(
              color: RangaColors.secondaryText,
            ),
          ),
        ),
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
    required this.showsToday,
    required this.note,
    required this.noteStyle,
    required this.line,
    required this.compare,
    required this.ground,
    this.progress = 1,
  });

  final double progress;
  final List<int> current;
  final List<int>? previous;
  final int span;
  final bool showsToday;
  final (int, String)? note;
  final TextStyle noteStyle;
  final Color line;
  final Color compare;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [...current, ...?previous];
    final top = math.max(values.fold(0, math.max), 1);
    final bottom = math.min(values.fold(0, math.min), 0);
    // A little room above the highest point, for the dot.
    const headroom = 8.0;
    final height = size.height - headroom;
    Offset at(int index, int value) => Offset(
      span <= 1 ? 0 : size.width * index / (span - 1),
      headroom + height - height * (value - bottom) / (top - bottom),
    );
    final zero = at(0, 0).dy;
    canvas.drawLine(
      Offset(0, zero),
      Offset(size.width, zero),
      Paint()
        ..color = ground
        ..strokeWidth = 1,
    );
    void dashed(Path path, Paint paint, double dash, double gap) {
      for (final metric in path.computeMetrics()) {
        for (
          var distance = 0.0;
          distance < metric.length;
          distance += dash + gap
        ) {
          canvas.drawPath(
            metric.extractPath(
              distance,
              math.min(distance + dash, metric.length),
            ),
            paint,
          );
        }
      }
    }

    Path pathOf(List<int> points) {
      final path = Path()..moveTo(at(0, points[0]).dx, at(0, points[0]).dy);
      for (var index = 1; index < points.length; index++) {
        final point = at(index, points[index]);
        path.lineTo(point.dx, point.dy);
      }
      if (progress >= 1) return path;
      // Only as far as it has drawn so far.
      final drawn = Path();
      for (final metric in path.computeMetrics()) {
        drawn.addPath(
          metric.extractPath(0, metric.length * progress),
          Offset.zero,
        );
      }
      return drawn;
    }

    if (showsToday && current.isNotEmpty) {
      final x = at(current.length - 1, 0).dx;
      dashed(
        Path()
          ..moveTo(x, 0)
          ..lineTo(x, zero),
        Paint()
          ..color = ground
          ..strokeWidth = 1,
        3,
        3,
      );
    }
    if (previous case final before? when before.isNotEmpty) {
      dashed(
        pathOf(before),
        Paint()
          ..color = compare
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
        5,
        4,
      );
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
    if (note case (final index, final word)
        when progress >= 0.9 && index > 0 && index < current.length) {
      final text = TextPainter(
        text: TextSpan(text: word, style: noteStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width / 3);
      // Left of the jump, half way up it.
      final from = at(index - 1, current[index - 1]);
      final to = at(index, current[index]);
      final x = (from.dx - text.width - 6).clamp(0.0, size.width - text.width);
      final y = ((from.dy + to.dy) / 2 - text.height / 2).clamp(
        0.0,
        size.height - text.height,
      );
      text.paint(canvas, Offset(x, y));
    }
    if (showsToday && progress >= 1) {
      canvas.drawCircle(
        at(current.length - 1, current.last),
        5,
        Paint()..color = line,
      );
    }
  }

  @override
  bool shouldRepaint(_PacePainter old) =>
      old.progress != progress ||
      old.span != span ||
      old.showsToday != showsToday ||
      old.note != note ||
      old.noteStyle != noteStyle ||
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
