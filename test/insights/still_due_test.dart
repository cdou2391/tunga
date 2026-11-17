import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/insights/still_due.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/planned/due_dates.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  // Midday in Rwanda on 14 Nov 2026.
  final now = DateTime.utc(2026, 11, 14, 10);
  final october = DateTime(2026, 10);
  final november = DateTime(2026, 11);
  var key = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 200000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  String plan(
    String title,
    int amount,
    DateTime firstDue, {
    Repeat repeat = Repeat.once,
    String currency = 'RWF',
  }) => ledger.plans.add(
    title: title,
    amountMinor: amount,
    firstDueOn: firstDue,
    repeat: repeat,
    currency: currency,
  );

  String pay(int amount, DateTime at) => ledger.recordManualPayment(
    accountId: wallet,
    amountMinor: amount,
    counterpartyName: 'Payee',
    idempotencyKey: 'pay:${key++}',
    occurredAt: at,
  );

  void settle(String planId, DateTime due, String paid, int amount) =>
      ledger.plans.settle(
        planId: planId,
        dueOn: due,
        transactionId: paid,
        amountMinor: amount,
      );

  PastDue outcomeOf(String title, [DateTime? month]) => stillDue(
    ledger,
    month ?? october,
    now,
    'RWF',
  ).past.singleWhere((due) => due.title == title);

  group('a past month', () {
    test('paid on time, by the month end', () {
      final rent = plan('Rent', 150000, calendarDay(2026, 10, 5));
      settle(
        rent,
        calendarDay(2026, 10, 5),
        pay(150000, DateTime(2026, 10, 5)),
        150000,
      );

      expect(outcomeOf('Rent').outcome, DueOutcome.paidByMonthEnd);
    });

    test('paid after the month, with the day it was paid', () {
      final internet = plan('Internet', 25000, calendarDay(2026, 10, 10));
      final paidAt = DateTime(2026, 11, 2, 9);
      settle(internet, calendarDay(2026, 10, 10), pay(25000, paidAt), 25000);

      final due = outcomeOf('Internet');
      expect(due.outcome, DueOutcome.paidLater);
      expect(due.paidOn!.toLocal(), paidAt);
    });

    test('paid on the last second of the month is on time', () {
      final rent = plan('Rent', 1000, calendarDay(2026, 10, 31));
      settle(
        rent,
        calendarDay(2026, 10, 31),
        pay(1000, DateTime(2026, 10, 31, 23, 59, 59)),
        1000,
      );

      expect(outcomeOf('Rent').outcome, DueOutcome.paidByMonthEnd);
    });

    test('partly paid, with what is left', () {
      final gym = plan('Gym', 20000, calendarDay(2026, 10, 12));
      settle(
        gym,
        calendarDay(2026, 10, 12),
        pay(5000, DateTime(2026, 10, 12)),
        5000,
      );

      final due = outcomeOf('Gym');
      expect(due.outcome, DueOutcome.partlyPaid);
      expect(due.remainingMinor, 15000);
    });

    test('settled by two payments, the second after the month', () {
      final fees = plan('Fees', 30000, calendarDay(2026, 10, 25));
      settle(
        fees,
        calendarDay(2026, 10, 25),
        pay(10000, DateTime(2026, 10, 25)),
        10000,
      );
      settle(
        fees,
        calendarDay(2026, 10, 25),
        pay(20000, DateTime(2026, 11, 1)),
        20000,
      );

      expect(outcomeOf('Fees').outcome, DueOutcome.paidLater);
    });

    test('skipped and cancelled', () {
      final water = plan('Water', 8000, calendarDay(2026, 10, 15));
      final tv = plan('TV', 9000, calendarDay(2026, 10, 18));
      ledger.plans.skip(water, calendarDay(2026, 10, 15));
      ledger.plans.cancel(tv, calendarDay(2026, 10, 18));

      expect(outcomeOf('Water').outcome, DueOutcome.skipped);
      expect(outcomeOf('TV').outcome, DueOutcome.cancelled);
      expect(outcomeOf('Water').remainingMinor, 0);
    });

    test('a payment reversed since no longer pays it', () {
      final phone = plan('Phone', 10000, calendarDay(2026, 10, 22));
      final paid = pay(10000, DateTime(2026, 10, 22));
      settle(phone, calendarDay(2026, 10, 22), paid, 10000);
      ledger.reverse(transactionId: paid, idempotencyKey: 'undo');

      final due = outcomeOf('Phone');
      expect(due.outcome, DueOutcome.unpaid);
      expect(due.remainingMinor, 10000);
    });

    test(
      'unpaid stays unpaid, and an archived plan shows only what was done',
      () {
        plan('School', 90000, calendarDay(2026, 10, 20));
        final old = plan('Old', 5000, calendarDay(2026, 10, 8));
        final kept = plan('Kept', 7000, calendarDay(2026, 10, 9));
        settle(
          kept,
          calendarDay(2026, 10, 9),
          pay(7000, DateTime(2026, 10, 9)),
          7000,
        );
        ledger.plans.archive(old);
        ledger.plans.archive(kept);

        final month = stillDue(ledger, october, now, 'RWF');
        expect(outcomeOf('School').outcome, DueOutcome.unpaid);
        expect(month.past.map((due) => due.title), isNot(contains('Old')));
        expect(outcomeOf('Kept').outcome, DueOutcome.paidByMonthEnd);
        expect(month.hasArchivedPlans, isTrue);
        expect(month.current, isNull);
      },
    );

    test('a paused plan has nothing due while paused', () {
      final club = plan(
        'Club',
        4000,
        calendarDay(2026, 9, 3),
        repeat: Repeat.monthly,
      );
      ledger.plans.pause(club, from: calendarDay(2026, 10, 1));

      expect(
        stillDue(
          ledger,
          october,
          now,
          'RWF',
        ).past.where((due) => due.title == 'Club'),
        isEmpty,
      );
    });

    test('a schedule changed mid-month shows the schedule as it is now', () {
      final bus = plan(
        'Bus pass',
        10000,
        calendarDay(2026, 9, 3),
        repeat: Repeat.monthly,
      );
      ledger.plans.changeSchedule(
        id: bus,
        from: calendarDay(2026, 10, 20),
        repeat: Repeat.monthly,
        amountMinor: 12000,
      );

      final october_ = stillDue(ledger, october, now, 'RWF').past
          .where((due) => due.title == 'Bus pass')
          .map(
            (due) => (due.occurrence.dueOn.day, due.occurrence.expectedMinor),
          )
          .toList();
      expect(october_, [(3, 10000), (20, 12000)]);
    });

    test('a month with no plans has nothing', () {
      expect(stillDue(ledger, october, now, 'RWF').isEmpty, isTrue);
    });
  });

  group('the current month', () {
    test('what is left, what is overdue, and the next due date', () {
      final rent = plan(
        'Rent',
        150000,
        calendarDay(2026, 10, 5),
        repeat: Repeat.monthly,
      );
      settle(
        rent,
        calendarDay(2026, 10, 5),
        pay(150000, DateTime(2026, 10, 5)),
        150000,
      );
      settle(
        rent,
        calendarDay(2026, 11, 5),
        pay(150000, DateTime(2026, 11, 5)),
        150000,
      );
      plan('Internet', 25000, calendarDay(2026, 11, 20));
      plan('School', 90000, calendarDay(2026, 10, 20));
      final gym = plan('Gym', 20000, calendarDay(2026, 11, 10));
      settle(
        gym,
        calendarDay(2026, 11, 10),
        pay(5000, DateTime(2026, 11, 10)),
        5000,
      );

      final current = stillDue(ledger, november, now, 'RWF').current!;
      expect(current.dueThisMonth.map((due) => due.remainingMinor), [
        15000,
        25000,
      ]);
      expect(current.overdue.single.remainingMinor, 90000);
      expect(current.next!.dueOn, calendarDay(2026, 11, 20));
      expect(current.owed.total.minor, 130000);
    });

    test('against recorded balances of spendable accounts only', () {
      ledger.createAccount(
        name: 'Savings',
        type: TrackedAccountType.savings,
        institution: 'My bank',
        openingBalanceMinor: 1000000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      ledger.createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 30000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      plan('Car', 260000, calendarDay(2026, 11, 28));

      final current = stillDue(ledger, november, now, 'RWF').current!;
      // MoMo 200,000 and cash 30,000; savings left out.
      expect(current.recorded.total.minor, 230000);
      expect(current.canCompare, isTrue);
      expect(current.shortMinor, 30000);
    });

    test('in another currency without a rate, it can\'t compare', () {
      plan('Course', 5000, calendarDay(2026, 11, 25), currency: 'USD');

      final current = stillDue(ledger, november, now, 'RWF').current!;
      expect(current.canCompare, isFalse);
      expect(current.owed.missing, ['USD']);
    });

    test('a later month has nothing', () {
      plan('Rent', 1000, calendarDay(2026, 12, 5));

      expect(stillDue(ledger, DateTime(2026, 12), now, 'RWF').isEmpty, isTrue);
    });
  });
}
