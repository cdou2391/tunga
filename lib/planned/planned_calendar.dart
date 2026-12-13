import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';

const List<String> _dayNames = [
  'Sun',
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
];

const List<String> _shortMonths = [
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
  'Dec',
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

/// The Sunday starting [day]'s week.
DateTime weekStart(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day - day.weekday % 7);

/// The days a calendar shows, first and last: [anchor]'s week, or its month.
(DateTime, DateTime) calendarRange(DateTime anchor, {required bool month}) {
  if (month) {
    return (
      DateTime.utc(anchor.year, anchor.month, 1),
      DateTime.utc(anchor.year, anchor.month + 1, 0),
    );
  }
  final start = weekStart(anchor);
  return (start, DateTime.utc(start.year, start.month, start.day + 6));
}

/// `8 – 14 Nov`, or `29 Nov – 5 Dec` across months.
String weekLabel(DateTime start) {
  final end = DateTime.utc(start.year, start.month, start.day + 6);
  final endText = '${end.day} ${_shortMonths[end.month - 1]}';
  return start.month == end.month
      ? '${start.day} – $endText'
      : '${start.day} ${_shortMonths[start.month - 1]} – $endText';
}

/// A week of days, or a whole month, with arrows to move along and a switch
/// between the two. Today has a ring, the chosen day is filled, and a day in
/// [marks] has a dot under it in that colour. Days are UTC calendar days.
/// Days after [lastDay] can't be chosen, nor moved on to.
class PlannedCalendar extends StatelessWidget {
  const PlannedCalendar({
    super.key,
    required this.anchor,
    required this.isMonth,
    required this.today,
    required this.selectedDay,
    required this.marks,
    required this.onMove,
    required this.onToggle,
    required this.onDayTap,
    this.lastDay,
  });

  /// A day in the week or month shown.
  final DateTime anchor;
  final bool isMonth;
  final DateTime today;
  final DateTime? selectedDay;
  final Map<DateTime, Color> marks;

  /// Back (-1) or on (1) a week or a month.
  final ValueChanged<int> onMove;
  final VoidCallback onToggle;
  final ValueChanged<DateTime> onDayTap;
  final DateTime? lastDay;

  List<List<DateTime?>> _weeks() {
    if (!isMonth) {
      final start = weekStart(anchor);
      return [
        [
          for (var offset = 0; offset < 7; offset++)
            DateTime.utc(start.year, start.month, start.day + offset),
        ],
      ];
    }
    final first = DateTime.utc(anchor.year, anchor.month, 1);
    final count = DateTime.utc(anchor.year, anchor.month + 1, 0).day;
    final cells = <DateTime?>[
      for (var blank = 0; blank < first.weekday % 7; blank++) null,
      for (var number = 1; number <= count; number++)
        DateTime.utc(anchor.year, anchor.month, number),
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
    final unit = isMonth ? 'month' : 'week';
    final title = Text(
      isMonth
          ? '${_monthNames[anchor.month - 1]} ${anchor.year}'
          : weekLabel(weekStart(anchor)),
      style: TungaText.sectionTitle.copyWith(fontSize: 17),
    );
    // At large text the title gets a line of its own.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final toggle = _toggle();
    final last = lastDay;
    final canGoOn =
        last == null || calendarRange(anchor, month: isMonth).$2.isBefore(last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stacked) title,
        Row(
          children: [
            Expanded(
              child: stacked
                  ? const SizedBox.shrink()
                  // A long month name shrinks rather than wrap.
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: title,
                    ),
            ),
            IconButton(
              tooltip: 'Previous $unit',
              icon: const Icon(Icons.chevron_left, size: 22),
              color: TungaColors.secondaryText,
              onPressed: () => onMove(-1),
            ),
            IconButton(
              tooltip: 'Next $unit',
              icon: const Icon(Icons.chevron_right, size: 22),
              color: TungaColors.secondaryText,
              onPressed: canGoOn ? () => onMove(1) : null,
            ),
            const SizedBox(width: TungaSpacing.fine),
            // Shrinks only when a narrow phone has very large text.
            if (stacked)
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: toggle),
              )
            else
              toggle,
          ],
        ),
        const SizedBox(height: TungaSpacing.fine),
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
                      style: TungaText.overline.copyWith(
                        fontSize: 11,
                        color: TungaColors.tertiaryText,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: TungaSpacing.fine),
        for (final week in _weeks())
          Row(
            children: [
              for (final day in week)
                Expanded(
                  child: day == null
                      ? const SizedBox.shrink()
                      : _Day(
                          day: day,
                          isToday: day == today,
                          isPast: day.isBefore(today),
                          isSelected: day == selectedDay,
                          mark: marks[day],
                          onTap: last != null && day.isAfter(last)
                              ? null
                              : () => onDayTap(day),
                        ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _toggle() => OutlinedButton(
    onPressed: onToggle,
    style: OutlinedButton.styleFrom(
      foregroundColor: TungaColors.text,
      side: BorderSide(color: TungaColors.border),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.only(left: 16, right: 10),
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.padded,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isMonth ? 'Week' : 'Month',
          style: TungaText.chip.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: TungaColors.text,
          ),
        ),
        const SizedBox(width: 4),
        Icon(isMonth ? Icons.expand_less : Icons.expand_more, size: 18),
      ],
    ),
  );
}

class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.isToday,
    required this.isPast,
    required this.isSelected,
    required this.mark,
    required this.onTap,
  });

  final DateTime day;
  final bool isToday;
  final bool isPast;
  final bool isSelected;
  final Color? mark;

  /// Null for a day that can't be chosen.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final numberColor = isSelected
        ? TungaColors.onPrimary
        : onTap == null
        ? TungaColors.tertiaryText
        : isToday
        ? TungaColors.primary
        : isPast
        ? TungaColors.secondaryText
        : TungaColors.text;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: isSelected,
      label:
          '${_dayNames[day.weekday % 7]} ${day.day} '
          '${_monthNames[day.month - 1]}'
          '${mark == null ? '' : ', planned payment'}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TungaSpacing.base),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected ? TungaColors.primary : null,
                  border: isToday && !isSelected
                      ? Border.all(color: TungaColors.primary, width: 1.5)
                      : null,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    maxLines: 1,
                    style: TungaText.body.copyWith(
                      color: numberColor,
                      fontWeight: isToday || isSelected
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              SizedBox(
                height: 5,
                child: switch (mark) {
                  final colour? => Container(
                    key: const ValueKey('day-mark'),
                    width: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colour,
                    ),
                  ),
                  null => null,
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
