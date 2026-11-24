/// One month by the phone's clock: from its first moment, up to but not
/// including the next one's. Insights, Trends and Progress all use it, so a
/// transaction near midnight falls in the same month on each.
///
/// A month starts on the 1st, or on payday, the 25th, when the person chooses
/// it: then 25 Oct – 24 Nov is one month.
typedef MonthBounds = ({DateTime from, DateTime until, int days});

/// The day months start on.
enum MonthStart {
  first(1, '1st'),
  payday(25, '25th');

  const MonthStart(this.day, this.label);

  final int day;
  final String label;
}

/// The day months start on, as chosen. Set by [MonthStartSetting].
MonthStart monthStart = MonthStart.first;

/// The month [day] falls in. Calendar views pass [MonthStart.first], since a
/// calendar shows calendar months whatever the choice.
MonthBounds monthBounds(DateTime day, {MonthStart? start}) {
  final startDay = (start ?? monthStart).day;
  final from = day.day >= startDay
      ? DateTime(day.year, day.month, startDay)
      : DateTime(day.year, day.month - 1, startDay);
  final until = DateTime(from.year, from.month + 1, startDay);
  return (from: from, until: until, days: _daysBetween(from, until));
}

/// The start of the month [months] before or after the one starting [from].
DateTime shiftMonths(DateTime from, int months) =>
    DateTime(from.year, from.month + months, from.day);

/// The calendar month a month is called by: the one most of its days are in.
/// From the 25th, that's the one it ends in, so 25 Oct – 24 Nov is November.
DateTime namedMonth(DateTime from) => from.day > 15
    ? DateTime(from.year, from.month + 1)
    : DateTime(from.year, from.month);

/// Which day of the month starting [from] [at] is: 1 on its first day.
int dayOfMonth(DateTime from, DateTime at) =>
    _daysBetween(from, DateTime(at.year, at.month, at.day)) + 1;

/// The last day of [bounds].
DateTime lastDay(MonthBounds bounds) =>
    DateTime(bounds.until.year, bounds.until.month, bounds.until.day - 1);

const List<String> _short = [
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

/// A day as `24 Nov`.
String shortDay(DateTime day) => '${day.day} ${_short[day.month - 1]}';

/// The days from [from] to [to]: `1 – 18 Nov`, `25 Oct – 24 Nov`, or
/// `25 Dec 2026 – 24 Jan 2027` across a new year.
String daySpan(DateTime from, DateTime to) {
  if (from.year == to.year && from.month == to.month && from.day == to.day) {
    return shortDay(from);
  }
  if (from.year != to.year) {
    return '${shortDay(from)} ${from.year} – ${shortDay(to)} ${to.year}';
  }
  if (from.month == to.month) {
    return '${from.day} – ${shortDay(to)}';
  }
  return '${shortDay(from)} – ${shortDay(to)}';
}

int _daysBetween(DateTime from, DateTime until) => DateTime.utc(
  until.year,
  until.month,
  until.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;
