import 'package:flutter/services.dart';

import '../ledger/currency.dart';
import 'due_dates.dart';
import 'planned_book.dart';
import 'planned_types.dart';

/// One reminder for the phone to show, for one due date of a plan.
class PhoneReminder {
  const PhoneReminder({
    required this.key,
    required this.at,
    required this.title,
    required this.text,
  });

  /// The plan and due date, so the same reminder is never shown twice.
  final String key;
  final DateTime at;
  final String title;
  final String text;

  Map<String, Object> toMap() => {
    'key': key,
    'at': at.millisecondsSinceEpoch,
    'title': title,
    'text': text,
  };

  @override
  bool operator ==(Object other) =>
      other is PhoneReminder &&
      other.key == key &&
      other.at == at &&
      other.title == title &&
      other.text == text;

  @override
  int get hashCode => Object.hash(key, at, title, text);
}

/// Reminders go out at 9 in the morning, Rwanda time.
const int _reminderHourUtc = 7;

/// The reminders the phone should hold now: for each active plan with
/// reminders on, its next two due dates still waiting for money in the coming
/// [days]. One whose time has passed is kept while its due date hasn't, so a
/// reminder already shown stays until it's paid or the day is over.
List<PhoneReminder> phoneRemindersFor(PlannedBook plans, {int days = 400}) {
  final today = plans.today;
  final reminders = <PhoneReminder>[];
  for (final plan in plans.plans()) {
    final before = plan.remindBefore;
    if (before == null || plan.status != PlanStatus.active) continue;
    final open = plans
        .occurrences(
          from: today,
          to: today.add(Duration(days: days)),
          planId: plan.id,
        )
        .where((occurrence) => occurrence.status.isOpen)
        .take(2);
    for (final occurrence in open) {
      final due = occurrence.dueOn;
      // Said as it will be when the reminder shows.
      final word = plan.isIncome ? 'Expected' : 'Due';
      final when = switch (before) {
        RemindBefore.onTheDay => '$word today',
        RemindBefore.oneDay => '$word tomorrow',
        RemindBefore.threeDays => '$word in 3 days',
      };
      reminders.add(
        PhoneReminder(
          key: '${plan.id}|${dayKey(due)}',
          at: DateTime.utc(
            due.year,
            due.month,
            due.day - before.days,
            _reminderHourUtc,
          ),
          title: plan.title,
          text: plan.remindShowsAmount
              ? '$when · ${formatMoney(occurrence.remainingMinor, plan.currency)}'
              : when,
        ),
      );
    }
  }
  return reminders;
}

/// Whether Ranga may show notifications.
enum NotificationAccess { granted, denied, blocked }

/// The phone's own notifications for planned payments.
abstract class PhoneReminders {
  /// Replaces every reminder the phone holds with [reminders]. A reminder
  /// left out is cancelled, and taken down if it's showing.
  Future<void> sync(List<PhoneReminder> reminders);

  /// Asks for permission to notify, where Android asks for it.
  Future<NotificationAccess> requestAccess();

  /// Opens Ranga's notification settings.
  Future<void> openSettings();
}

/// Android alarms and notifications. They're best effort: Android's battery
/// rules can delay one, and a failure never stops the app.
class AndroidPhoneReminders implements PhoneReminders {
  const AndroidPhoneReminders();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.ranga/reminders',
  );

  @override
  Future<void> sync(List<PhoneReminder> reminders) async {
    try {
      await _channel.invokeMethod<void>('sync', {
        'reminders': [for (final reminder in reminders) reminder.toMap()],
      });
    } on PlatformException {
      // Tried again the next time the app opens or closes.
    } on MissingPluginException {
      // Not on Android.
    }
  }

  @override
  Future<NotificationAccess> requestAccess() async {
    try {
      final answer = await _channel.invokeMethod<String>('requestAccess');
      return NotificationAccess.values
              .where((access) => access.name == answer)
              .firstOrNull ??
          NotificationAccess.denied;
    } on PlatformException {
      return NotificationAccess.denied;
    } on MissingPluginException {
      return NotificationAccess.denied;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openSettings');
    } on PlatformException {
      // Nothing to open.
    } on MissingPluginException {
      // Not on Android.
    }
  }
}

/// Brings the phone's reminders in line with the plans.
Future<void> syncPhoneReminders(PlannedBook plans, PhoneReminders phone) =>
    phone.sync(phoneRemindersFor(plans));
