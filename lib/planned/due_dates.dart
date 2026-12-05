/// How often a planned payment falls due.
enum Repeat {
  once('ONCE'),
  weekly('WEEKLY'),
  monthly('MONTHLY'),
  yearly('YEARLY');

  const Repeat(this.wire);

  final String wire;

  static Repeat fromWire(String wire) =>
      values.firstWhere((repeat) => repeat.wire == wire);
}

/// A calendar day, with no time: midnight UTC of that date.
DateTime calendarDay(int year, int month, int day) =>
    DateTime.utc(year, month, day);

/// [date]'s calendar day, ignoring its time.
DateTime dayOf(DateTime date) => DateTime.utc(date.year, date.month, date.day);

/// Today in Rwanda, which has one fixed time zone, UTC+2.
DateTime rwandaToday(DateTime now) =>
    dayOf(now.toUtc().add(const Duration(hours: 2)));

/// A day as stored: `2026-11-30`.
String dayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

DateTime parseDay(String key) {
  final parts = key.split('-').map(int.parse).toList();
  return calendarDay(parts[0], parts[1], parts[2]);
}

int _daysIn(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// The [index]th due date of a schedule starting on [first]: [every] weeks,
/// months or years later each time, such as every 3 months for quarterly. A
/// monthly or yearly date that doesn't exist, such as the 31st in April or
/// 29 February in other years, falls on the month's last day, and the next one
/// goes back to the starting day.
DateTime nthDueDate(DateTime first, Repeat repeat, int index, {int every = 1}) {
  index *= every;
  switch (repeat) {
    case Repeat.once:
      return first;
    case Repeat.weekly:
      return calendarDay(first.year, first.month, first.day + 7 * index);
    case Repeat.monthly:
      final months = first.month - 1 + index;
      final year = first.year + months ~/ 12;
      final month = months % 12 + 1;
      final days = _daysIn(year, month);
      return calendarDay(year, month, first.day > days ? days : first.day);
    case Repeat.yearly:
      final year = first.year + index;
      final days = _daysIn(year, first.month);
      return calendarDay(
        year,
        first.month,
        first.day > days ? days : first.day,
      );
  }
}

/// The due dates of a schedule starting on [first] that fall from [from] to
/// [to], both included, and not after [endsOn].
Iterable<DateTime> dueDatesBetween({
  required DateTime first,
  required Repeat repeat,
  required DateTime from,
  required DateTime to,
  DateTime? endsOn,
  int every = 1,
}) sync* {
  final last = endsOn != null && endsOn.isBefore(to) ? endsOn : to;
  if (last.isBefore(first)) return;
  if (repeat == Repeat.once) {
    if (!first.isBefore(from)) yield first;
    return;
  }
  // Start a little before [from] rather than walking from the first date.
  var index = switch (repeat) {
    Repeat.weekly => from.difference(first).inDays ~/ 7 - 1,
    Repeat.monthly =>
      (from.year - first.year) * 12 + from.month - first.month - 1,
    Repeat.yearly => from.year - first.year - 1,
    Repeat.once => 0,
  };
  // In steps of [every].
  index = index ~/ every;
  if (index < 0) index = 0;
  while (true) {
    final due = nthDueDate(first, repeat, index, every: every);
    if (due.isAfter(last)) return;
    if (!due.isBefore(from)) yield due;
    index++;
  }
}
