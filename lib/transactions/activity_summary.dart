import '../accounts/account_labels.dart';

/// Which day group a date belongs to.
enum ActivityDay {
  today('Today'),
  yesterday('Yesterday'),
  earlier('Earlier');

  const ActivityDay(this.label);

  final String label;

  static ActivityDay of(DateTime occurred, DateTime now) {
    final local = occurred.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final start = DateTime(now.year, now.month, now.day);
    if (!day.isBefore(start)) return ActivityDay.today;
    return day == DateTime(now.year, now.month, now.day - 1)
        ? ActivityDay.yesterday
        : ActivityDay.earlier;
  }
}

/// When something happened, at a glance: the time today, and otherwise the date,
/// with the year only if it isn't this year.
String formatActivityWhen(DateTime occurred, DateTime now) {
  final local = occurred.toLocal();
  if (ActivityDay.of(occurred, now) == ActivityDay.today) {
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
  final date = formatDate(local);
  return local.year == now.year
      ? date.substring(0, date.lastIndexOf(' '))
      : date;
}
