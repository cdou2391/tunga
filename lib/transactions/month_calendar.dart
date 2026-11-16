import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

const List<String> _dayNames = [
  'Sun',
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
];

const List<String> _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The month and year of [month], such as `October 2026`.
String formatMonth(DateTime month) =>
    '${_monthNames[month.month - 1]} ${month.year}';

/// Every day of one month in a grid, Sunday to Saturday, with arrows to move
/// between months. Days after [today] can't be chosen, because nothing has
/// happened on them yet, unless [canChooseFuture]. A day in [marks] has a dot
/// under it in that colour.
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({
    super.key,
    required this.month,
    required this.today,
    required this.selectedDay,
    required this.onPrevious,
    required this.onNext,
    required this.onDayTap,
    this.marks = const {},
    this.canChooseFuture = false,
  });

  /// The first day of the month.
  final DateTime month;
  final DateTime today;
  final DateTime? selectedDay;
  final VoidCallback onPrevious;

  /// Null when this is the current month.
  final VoidCallback? onNext;
  final ValueChanged<DateTime> onDayTap;

  /// Days with a dot, by calendar day whatever their time zone.
  final Map<DateTime, Color> marks;
  final bool canChooseFuture;

  /// The month's days in weeks, with null for the days around them.
  List<List<DateTime?>> _weeks() {
    final count = DateTime(month.year, month.month + 1, 0).day;
    final cells = <DateTime?>[
      for (var blank = 0; blank < month.weekday % 7; blank++) null,
      for (var number = 1; number <= count; number++)
        DateTime(month.year, month.month, number),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    return [
      for (var start = 0; start < cells.length; start += 7)
        cells.sublist(start, start + 7),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final dots = {
      for (final MapEntry(key: day, value: colour) in marks.entries)
        _key(day): colour,
    };
    // No card and no tiles: the days sit on the ground.
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left, size: 20),
              color: RangaColors.secondaryText,
              onPressed: onPrevious,
            ),
            Expanded(
              child: Text(
                formatMonth(month),
                textAlign: TextAlign.center,
                style: RangaText.sectionTitle.copyWith(fontSize: 16),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right, size: 20),
              color: RangaColors.secondaryText,
              onPressed: onNext,
            ),
          ],
        ),
        const SizedBox(height: RangaSpacing.fine),
        Row(
          children: [
            for (final name in _dayNames)
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      name.toUpperCase(),
                      semanticsLabel: name,
                      maxLines: 1,
                      style: RangaText.overline.copyWith(
                        fontSize: 10,
                        color: RangaColors.tertiaryText,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: RangaSpacing.base),
        for (final week in _weeks())
          Row(
            children: [
              for (final day in week)
                Expanded(
                  child: day == null
                      ? const SizedBox.shrink()
                      : _Day(
                          day: day,
                          today: today,
                          selectedDay: selectedDay,
                          onTap: onDayTap,
                          mark: dots[_key(day)],
                          canChooseFuture: canChooseFuture,
                        ),
                ),
            ],
          ),
      ],
    );
  }
}

int _key(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.today,
    required this.selectedDay,
    required this.onTap,
    this.mark,
    this.canChooseFuture = false,
  });

  final DateTime day;
  final DateTime today;
  final DateTime? selectedDay;
  final ValueChanged<DateTime> onTap;
  final Color? mark;
  final bool canChooseFuture;

  @override
  Widget build(BuildContext context) {
    final isSelected = selectedDay != null && _key(day) == _key(selectedDay!);
    final isToday = _key(day) == _key(today);
    final isFuture = !canChooseFuture && _key(day) > _key(today);
    final numberColor = isFuture
        ? RangaColors.tertiaryText
        : isToday && !isSelected
        ? RangaColors.primary
        : RangaColors.text;
    return Semantics(
      button: true,
      enabled: !isFuture,
      selected: isSelected,
      label:
          '${_dayNames[day.weekday % 7]} ${day.day} '
          '${_monthNames[day.month - 1]}'
          '${mark == null ? '' : ', planned payment'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: isFuture ? null : () => onTap(day),
        customBorder: const CircleBorder(),
        child: SizedBox(
          height: RangaSpacing.tapTarget,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Center(
                // The chosen day is a ring on a raised circle.
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: isSelected
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          color: RangaColors.raised,
                          border: Border.all(color: RangaColors.primary),
                        )
                      : null,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${day.day}',
                      maxLines: 1,
                      style: RangaText.body.copyWith(
                        color: numberColor,
                        fontWeight: isFuture
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              if (mark case final colour?)
                Positioned(
                  bottom: 6,
                  child: Container(
                    key: const ValueKey('day-mark'),
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colour,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
