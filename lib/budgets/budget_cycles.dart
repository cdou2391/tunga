import '../insights/month_bounds.dart';

/// A budget cycle is a month as Insights counts it, from the 1st or from the
/// 25th as Month starts on says, named `YYYY-MM` by the calendar month it's
/// called by: 25 Oct – 24 Nov is `2026-11`. The name stays the same whichever
/// start is chosen, so budgets follow the choice just as Insights does.
///
/// Names sort as the cycles do, so they compare as strings.
abstract final class BudgetCycles {
  static final RegExp _name = RegExp(r'^(\d{4})-(\d{2})$');

  /// The cycle [day] falls in.
  static String of(DateTime day) => _nameOf(namedMonth(monthBounds(day).from));

  /// The cycle's days: from its first, up to but not including the next
  /// cycle's.
  static MonthBounds bounds(String cycle) {
    final (year, month) = _parts(cycle);
    // The 15th is in the cycle named after its month, from either start.
    return monthBounds(DateTime(year, month, 15));
  }

  /// The cycle [count] after [cycle], or before it when negative.
  static String shift(String cycle, int count) {
    final (year, month) = _parts(cycle);
    return _nameOf(DateTime(year, month + count));
  }

  static String next(String cycle) => shift(cycle, 1);

  /// Every cycle from [from] up to but not including [until].
  static List<String> between(String from, String until) => [
    for (var cycle = from; cycle.compareTo(until) < 0; cycle = next(cycle))
      cycle,
  ];

  static bool isValid(String cycle) {
    final match = _name.firstMatch(cycle);
    if (match == null) return false;
    final month = int.parse(match.group(2)!);
    return month >= 1 && month <= 12;
  }

  static (int, int) _parts(String cycle) {
    final match = _name.firstMatch(cycle);
    if (match == null || !isValid(cycle)) {
      throw ArgumentError.value(cycle, 'cycle', 'Not a cycle like 2026-11');
    }
    return (int.parse(match.group(1)!), int.parse(match.group(2)!));
  }

  static String _nameOf(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-'
      '${month.month.toString().padLeft(2, '0')}';
}
