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

/// The days of one month in a strip that scrolls sideways, with arrows to move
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

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          RangaSpacing.base,
          RangaSpacing.fine,
          RangaSpacing.base,
          12,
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
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: onNext,
                ),
              ],
            ),
            const SizedBox(height: RangaSpacing.fine),
            // A new month starts again from its own position.
            _DayStrip(
              key: ValueKey(month),
              month: month,
              today: today,
              selectedDay: selectedDay,
              onDayTap: onDayTap,
            ),
          ],
        ),
      ),
    );
  }
}

class _DayStrip extends StatefulWidget {
  const _DayStrip({
    super.key,
    required this.month,
    required this.today,
    required this.selectedDay,
    required this.onDayTap,
  });

  final DateTime month;
  final DateTime today;
  final DateTime? selectedDay;
  final ValueChanged<DateTime> onDayTap;

  @override
  State<_DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<_DayStrip> {
  // Narrow enough that a part of the next day shows, a hint to swipe.
  static const double _dayWidth = 48;

  final _scroll = ScrollController();

  bool get _isThisMonth =>
      widget.month.year == widget.today.year &&
      widget.month.month == widget.today.month;

  @override
  void initState() {
    super.initState();
    // This month opens with today in the middle, and an older one at its start.
    if (_isThisMonth) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final position = _scroll.position;
        final middle =
            (widget.today.day - 1) * _dayWidth -
            (position.viewportDimension - _dayWidth) / 2;
        _scroll.jumpTo(middle.clamp(0, position.maxScrollExtent));
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final month = widget.month;
    final days = DateTime(month.year, month.month + 1, 0).day;
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var number = 1; number <= days; number++)
            SizedBox(
              width: _dayWidth,
              child: _Day(
                day: DateTime(month.year, month.month, number),
                today: widget.today,
                selectedDay: widget.selectedDay,
                onTap: widget.onDayTap,
              ),
            ),
        ],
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
    final text = Theme.of(context).textTheme;
    final name = _dayNames[day.weekday % 7];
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
      label: '$name ${day.day} ${_monthNames[day.month - 1]}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name,
                maxLines: 1,
                style: text.bodySmall?.copyWith(
                  color: isSelected || isToday
                      ? RangaColors.text
                      : RangaColors.secondaryText,
                  fontWeight: isSelected || isToday ? FontWeight.w700 : null,
                ),
              ),
            ),
            const SizedBox(height: RangaSpacing.fine),
            Material(
              color: isSelected
                  ? RangaColors.darkEvergreen
                  : isFuture
                  ? Colors.transparent
                  : RangaColors.iconTint,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(RangaSpacing.base + 2),
                side: isToday && !isSelected
                    ? const BorderSide(color: RangaColors.primary)
                    : BorderSide.none,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: isFuture ? null : () => onTap(day),
                child: SizedBox(
                  height: 44,
                  width: double.infinity,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${day.day}',
                        maxLines: 1,
                        style: text.titleSmall?.copyWith(
                          color: numberColor,
                          fontWeight: isSelected ? FontWeight.w700 : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
