import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/phone_reminders.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _Phone implements PhoneReminders {
  _Phone(this.access);

  NotificationAccess access;
  int asked = 0;
  List<PhoneReminder>? synced;

  @override
  Future<void> sync(List<PhoneReminder> reminders) async => synced = reminders;

  @override
  Future<NotificationAccess> requestAccess() async {
    asked++;
    return access;
  }

  @override
  Future<void> openSettings() async {}
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  // Midday in Rwanda on 13 Nov 2026.
  final now = DateTime.utc(2026, 11, 13, 10);

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 1000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  String rent() => ledger.plans.add(
    title: 'Rent',
    amountMinor: 150000,
    firstDueOn: day(2026, 10, 31),
    repeat: Repeat.monthly,
  );

  group('what the phone holds', () {
    test('nothing until a plan has reminders on', () {
      rent();
      expect(phoneRemindersFor(ledger.plans), isEmpty);
    });

    test('the next two due dates, at 9 in Rwanda, without the amount', () {
      final id = rent();
      ledger.plans.setReminder(id, RemindBefore.oneDay);

      final reminders = phoneRemindersFor(ledger.plans);
      expect(reminders.map((r) => r.at), [
        DateTime.utc(2026, 11, 29, 7),
        DateTime.utc(2026, 12, 30, 7),
      ]);
      expect(reminders.first.key, '$id|2026-11-30');
      expect(reminders.first.title, 'Rent');
      expect(reminders.first.text, 'Due tomorrow');
    });

    test('the amount only when the person chooses it', () {
      final id = rent();
      ledger.plans.setReminder(id, RemindBefore.threeDays, showAmount: true);

      final reminder = phoneRemindersFor(ledger.plans).first;
      expect(reminder.text, 'Due in 3 days · RWF 150,000');
      expect(reminder.at, DateTime.utc(2026, 11, 27, 7));
      expect(ledger.plans.plan(id).remindShowsAmount, isTrue);
    });

    test('a due date paid or skipped drops out, with no duplicates', () {
      final id = rent();
      ledger.plans.setReminder(id, RemindBefore.onTheDay);
      final before = phoneRemindersFor(ledger.plans);

      ledger.plans.skip(id, day(2026, 11, 30));
      final after = phoneRemindersFor(ledger.plans);
      expect(after.map((r) => r.key), ['$id|2026-12-31', '$id|2027-01-31']);
      expect(after.map((r) => r.key).toSet(), hasLength(2));
      expect(after, isNot(equals(before)));

      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 150000,
        idempotencyKey: 'pay:1',
        occurredAt: DateTime.utc(2026, 11, 13, 9),
      );
      ledger.plans.settle(
        planId: id,
        dueOn: day(2026, 12, 31),
        transactionId: paid,
        amountMinor: 150000,
      );
      expect(phoneRemindersFor(ledger.plans).first.key, '$id|2027-01-31');
    });

    test('paused, archived or turned off: none', () {
      final id = rent();
      ledger.plans.setReminder(id, RemindBefore.oneDay);

      ledger.plans.pause(id);
      expect(phoneRemindersFor(ledger.plans), isEmpty);
      ledger.plans.resume(id);
      expect(phoneRemindersFor(ledger.plans), isNotEmpty);

      ledger.plans.archive(id);
      expect(phoneRemindersFor(ledger.plans), isEmpty);
      ledger.plans.restore(id);

      ledger.plans.setReminder(id, null, showAmount: true);
      expect(phoneRemindersFor(ledger.plans), isEmpty);
      expect(ledger.plans.plan(id).remindShowsAmount, isFalse);
    });
  });

  group('the form', () {
    Future<void> open(WidgetTester tester, _Phone phone, {String? id}) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: PlanFormScreen(
            ledger: ledger,
            plan: id == null ? null : ledger.plans.plan(id),
            now: () => now,
            phoneReminders: phone,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('turning one on asks to notify, then sets the reminder', (
      tester,
    ) async {
      final id = rent();
      final phone = _Phone(NotificationAccess.granted);
      await open(tester, phone, id: id);

      await tap(tester, find.text('Off'));
      await tap(tester, find.text('1 day before').last);
      expect(phone.asked, 1);
      expect(find.text('Show the amount'), findsOneWidget);
      await tap(tester, find.text('Save changes'));

      expect(ledger.plans.plan(id).remindBefore, RemindBefore.oneDay);
      expect(ledger.plans.plan(id).remindShowsAmount, isFalse);
      expect(phone.synced, hasLength(2));
    });

    testWidgets('without permission it stays off and says how to fix it', (
      tester,
    ) async {
      final id = rent();
      final phone = _Phone(NotificationAccess.blocked);
      await open(tester, phone, id: id);

      await tap(tester, find.text('Off'));
      await tap(tester, find.text('On the day').last);

      expect(find.text('Notifications are off for tunga'), findsOneWidget);
      expect(find.text('Show the amount'), findsNothing);
      await tap(tester, find.text('Save changes'));
      expect(ledger.plans.plan(id).remindBefore, isNull);
    });
  });
}
