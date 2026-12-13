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
