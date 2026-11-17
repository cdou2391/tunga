/// One calendar month by the phone's clock: from its first moment, up to but
/// not including the next month's. Activity and Insights both use it, so a
/// transaction near midnight falls in the same month on both.
typedef MonthBounds = ({DateTime from, DateTime until, int days});

/// The month [day] falls in.
MonthBounds monthBounds(DateTime day) => (
  from: DateTime(day.year, day.month),
  until: DateTime(day.year, day.month + 1),
  days: DateTime(day.year, day.month + 1, 0).day,
);
