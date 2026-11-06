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
/// happened on them yet.
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({
    super.key,
    required this.month,
    required this.today,
    required this.selectedDay,
    required this.onPrevious,
    required this.onNext,
    required this.onDayTap,
  });

  /// The first day of the month.
  final DateTime month;
  final DateTime today;
  final DateTime? selectedDay;
  final VoidCallback onPrevious;

  /// Null when this is the current month.
  final VoidCallback? onNext;
  final ValueChanged<DateTime> onDayTap;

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
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          RangaSpacing.base,
          RangaSpacing.fine,
          RangaSpacing.base,
          RangaSpacing.base,
        ),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: onPrevious,
                ),
                Expanded(
                  child: Text(
                    formatMonth(month),
                    textAlign: TextAlign.center,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: onNext,
                ),
              ],
            ),
            Row(
              children: [
                for (final name in _dayNames)
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          name,
                          maxLines: 1,
                          style: text.bodySmall?.copyWith(
                            color: RangaColors.secondaryText,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: RangaSpacing.fine),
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
                            ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    required this.day,
    required this.today,
    required this.selectedDay,
    required this.onTap,
  });

  final DateTime day;
  final DateTime today;
  final DateTime? selectedDay;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final isSelected = day == selectedDay;
    final isToday = day == today;
    final isFuture = day.isAfter(today);
    final numberColor = isSelected
        ? Colors.white
        : isFuture
        ? RangaColors.secondaryText
        : RangaColors.text;
    return Semantics(
      button: true,
      enabled: !isFuture,
      selected: isSelected,
      label:
          '${_dayNames[day.weekday % 7]} ${day.day} '
          '${_monthNames[day.month - 1]}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: isSelected
              ? RangaColors.darkEvergreen
              : isFuture
              ? Colors.transparent
              : RangaColors.iconTint,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
            side: isToday && !isSelected
                ? const BorderSide(color: RangaColors.primary)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: isFuture ? null : () => onTap(day),
            child: SizedBox(
              height: 40,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.day}',
                    maxLines: 1,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: numberColor,
                      fontWeight: isSelected ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
