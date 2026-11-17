import '../ledger/currency.dart';
import 'due_dates.dart';
import 'planned_types.dart';

const List<String> _months = [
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

/// A due date, such as `30 Nov`, with its year when it isn't [today]'s.
String dayLabel(DateTime day, {DateTime? today}) {
  final short = '${day.day} ${_months[day.month - 1]}';
  return today != null && today.year == day.year ? short : '$short ${day.year}';
}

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

/// A month, such as `November`, with its year when it isn't [today]'s.
String monthLabel(DateTime day, DateTime today) {
  final name = _monthNames[day.month - 1];
  return today.year == day.year ? name : '$name ${day.year}';
}

extension RepeatLabels on Repeat {
  String get label => switch (this) {
    Repeat.once => 'Once',
    Repeat.weekly => 'Weekly',
    Repeat.monthly => 'Monthly',
    Repeat.yearly => 'Yearly',
  };
}

/// How often, and from when: `Monthly from 31 Oct 2026` or `Once, 30 Nov 2026`.
String scheduleLabel(PlanSchedule schedule) {
  final from = dayLabel(schedule.startsOn);
  final until = schedule.endsOn == null
      ? ''
      : ' until ${dayLabel(schedule.endsOn!)}';
  return schedule.repeat == Repeat.once
      ? 'Once, $from'
      : '${schedule.repeat.label} from $from$until';
}

/// Where an occurrence stands, in a few words.
String occurrenceLabel(Occurrence occurrence, DateTime today) {
  final due = dayLabel(occurrence.dueOn, today: today);
  if (occurrence.isIncome) {
    return switch (occurrence.status) {
      OccurrenceStatus.upcoming => 'Expected $due',
      OccurrenceStatus.due => 'Expected today',
      OccurrenceStatus.overdue => 'Was expected $due',
      OccurrenceStatus.partlyPaid =>
        '${formatMoney(occurrence.remainingMinor, occurrence.currency)} to come · '
            'expected $due',
      OccurrenceStatus.paid => 'Received · expected $due',
      OccurrenceStatus.skipped => 'Skipped · expected $due',
      OccurrenceStatus.cancelled => 'Cancelled · expected $due',
    };
  }
  return switch (occurrence.status) {
    OccurrenceStatus.upcoming => 'Due $due',
    OccurrenceStatus.due => 'Due today',
    OccurrenceStatus.overdue => 'Was due $due',
    OccurrenceStatus.partlyPaid =>
      '${formatMoney(occurrence.remainingMinor, occurrence.currency)} left · '
          'due $due',
    OccurrenceStatus.paid => 'Paid · due $due',
    OccurrenceStatus.skipped => 'Skipped · due $due',
    OccurrenceStatus.cancelled => 'Cancelled · due $due',
  };
}

extension RemindBeforeLabels on RemindBefore {
  String get label => switch (this) {
    RemindBefore.onTheDay => 'On the day',
    RemindBefore.oneDay => '1 day before',
    RemindBefore.threeDays => '3 days before',
  };
}
