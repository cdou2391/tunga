import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/data/database/schema_v18.dart';
import 'package:tunga/ledger/currency.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_book.dart';
import 'package:tunga/planned/planned_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PlannedBook plans;
  late String wallet;
  // tunga's day is Rwanda's: 10:00 UTC is midday there.
  var now = DateTime.utc(2026, 11, 13, 10);

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  setUp(() {
    now = DateTime.utc(2026, 11, 13, 10);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    plans = ledger.plans;
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 1000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  String rent({int amount = 150000, DateTime? first}) => plans.add(
    title: 'Rent',
    amountMinor: amount,
    firstDueOn: first ?? day(2026, 10, 31),
    repeat: Repeat.monthly,
    categoryId: 'category:housing',
  );

  String pay(int amount, {String key = 'pay:1'}) => ledger.recordManualPayment(
    accountId: wallet,
    amountMinor: amount,
    idempotencyKey: key,
    occurredAt: DateTime.utc(2026, 11, 1, 9),
  );

  Occurrence november() =>
      plans.occurrence(plans.plans().single.id, day(2026, 11, 30));

  group('occurrences', () {
    test('are worked out from the schedule, with where each stands', () {
      final id = rent();

      final found = plans.occurrences(
        from: day(2026, 10, 1),
        to: day(2026, 12, 31),
      );
      expect(found.map((o) => o.dueOn), [
        day(2026, 10, 31),
        day(2026, 11, 30),
        day(2026, 12, 31),
      ]);
      expect(found.map((o) => o.status), [
        OccurrenceStatus.overdue,
        OccurrenceStatus.upcoming,
        OccurrenceStatus.upcoming,
      ]);
      expect(
        found.every((o) => o.planId == id && o.expectedMinor == 150000),
        isTrue,
      );

      now = DateTime.utc(2026, 11, 30, 10);
      expect(november().status, OccurrenceStatus.due);
    });

    test('nothing is stored until something happens to one', () {
      rent();
      plans.occurrences(from: day(2026, 1, 1), to: day(2030, 12, 31));

      expect(database.db.select('SELECT * FROM planned_occurrences'), isEmpty);
    });

    test('everything still open, up to a day', () {
      final id = rent();
      plans.add(
        title: 'School fees',
        amountMinor: 300000,
        firstDueOn: day(2026, 11, 20),
      );
      plans.settle(
        planId: id,
        dueOn: day(2026, 10, 31),
        transactionId: pay(150000),
        amountMinor: 150000,
      );

      expect(plans.openUpTo(day(2026, 11, 30)).map((o) => o.dueOn), [
        day(2026, 11, 20),
        day(2026, 11, 30),
      ]);
    });

    test('survive a restart', () {
      final id = rent();
      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: pay(100000),
        amountMinor: 100000,
      );

      final reopened = PlannedBook(database.db, now: () => now);
      expect(
        reopened.occurrence(id, day(2026, 11, 30)).status,
        OccurrenceStatus.partlyPaid,
      );
      expect(reopened.plan(id).title, 'Rent');
    });
  });

  group('settling', () {
    test('partly, then fully, without posting anything', () {
      final id = rent();
      final first = pay(100000);
      final second = pay(50000, key: 'pay:2');
      final balance = ledger.balanceOf(wallet);
      final activities = ledger.activities().length;

      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: first,
        amountMinor: 100000,
      );
      expect(november().status, OccurrenceStatus.partlyPaid);
      expect(november().remainingMinor, 50000);

      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: second,
        amountMinor: 50000,
      );
      expect(november().status, OccurrenceStatus.paid);
      expect(november().remainingMinor, 0);

      expect(ledger.balanceOf(wallet), balance);
      expect(ledger.activities(), hasLength(activities));
    });

    test(
      'can\'t take more than what\'s left, unless the amount was different',
      () {
        final id = rent();
        final big = pay(180000);

        expect(
          () => plans.settle(
            planId: id,
            dueOn: day(2026, 11, 30),
            transactionId: big,
            amountMinor: 180000,
          ),
          throwsA(
            isA<PlannedException>().having(
              (e) => e.code,
              'code',
              PlannedErrorCode.overAllocated,
            ),
          ),
        );

        plans.settle(
          planId: id,
          dueOn: day(2026, 11, 30),
          transactionId: big,
          amountMinor: 180000,
          amountWasDifferent: true,
        );
        expect(november().status, OccurrenceStatus.paid);
        expect(november().choice, OccurrenceChoice.settledDifferent);
      },
    );

    test('one transaction can\'t count for more than it moved', () {
      final id = rent();
      final payment = pay(150000);
      plans.settle(
        planId: id,
        dueOn: day(2026, 10, 31),
        transactionId: payment,
        amountMinor: 100000,
      );

      expect(
        () => plans.settle(
          planId: id,
          dueOn: day(2026, 11, 30),
          transactionId: payment,
          amountMinor: 100000,
        ),
        throwsA(
          isA<PlannedException>().having(
            (e) => e.code,
            'code',
            PlannedErrorCode.overAllocated,
          ),
        ),
      );
      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: payment,
        amountMinor: 50000,
      );
      expect(plans.settlementsBy(payment), hasLength(2));
    });

    test('a reversed transaction no longer counts, and can\'t be linked', () {
      final id = rent();
      final payment = pay(150000);
      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: payment,
        amountMinor: 150000,
      );

      ledger.reverse(transactionId: payment, idempotencyKey: 'undo:1');

      expect(november().status, OccurrenceStatus.upcoming);
      expect(
        () => plans.settle(
          planId: id,
          dueOn: day(2026, 12, 31),
          transactionId: payment,
          amountMinor: 1000,
        ),
        throwsA(
          isA<PlannedException>().having(
            (e) => e.code,
            'code',
            PlannedErrorCode.invalidTransaction,
          ),
        ),
      );
    });

    test('unlinking opens it again', () {
      final id = rent();
      final payment = pay(150000);
      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: payment,
        amountMinor: 150000,
      );

      plans.unsettle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: payment,
      );
      expect(november().status, OccurrenceStatus.upcoming);
    });

    test('only a real due date can be settled', () {
      final id = rent();

      expect(
        () => plans.settle(
          planId: id,
          dueOn: day(2026, 11, 15),
          transactionId: pay(1000),
          amountMinor: 1000,
        ),
        throwsA(
          isA<PlannedException>().having(
            (e) => e.code,
            'code',
            PlannedErrorCode.notFound,
          ),
        ),
      );
    });
  });

  test('a plan in dollars is settled by a payment made in dollars', () {
    final id = plans.add(
      title: 'Netflix',
      amountMinor: 1100,
      currency: 'USD',
      firstDueOn: day(2026, 11, 20),
    );
    // Charged to the franc wallet.
    final paid = ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 15950,
      originalAmount: const Money(1100, 'USD'),
      idempotencyKey: 'netflix',
      occurredAt: DateTime.utc(2026, 11, 20, 9),
    );

    expect(
      plans.linkCandidates(id, day(2026, 11, 20)).single.availableMinor,
      1100,
    );
    plans.settle(
      planId: id,
      dueOn: day(2026, 11, 20),
      transactionId: paid,
      amountMinor: 1100,
    );
    expect(
      plans.occurrence(id, day(2026, 11, 20)).status,
      OccurrenceStatus.paid,
    );
  });

  for (final dollarsFirst in [true, false]) {
    test('it counts in one currency, dollarsFirst=$dollarsFirst', () {
      final dollars = plans.add(
        title: 'Netflix',
        amountMinor: 1100,
        currency: 'USD',
        firstDueOn: day(2026, 11, 20),
      );
      final francs = plans.add(
        title: 'Netflix francs',
        amountMinor: 15950,
        firstDueOn: day(2026, 11, 20),
      );
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 15950,
        originalAmount: const Money(1100, 'USD'),
        idempotencyKey: 'netflix',
        occurredAt: DateTime.utc(2026, 11, 20, 9),
      );
      // Only part of it.
      plans.settle(
        planId: dollarsFirst ? dollars : francs,
        dueOn: day(2026, 11, 20),
        transactionId: paid,
        amountMinor: 500,
      );
      final other = dollarsFirst ? francs : dollars;
      expect(plans.linkCandidates(other, day(2026, 11, 20)), isEmpty);
      expect(
        () => plans.settle(
          planId: other,
          dueOn: day(2026, 11, 20),
          transactionId: paid,
          amountMinor: 100,
        ),
        throwsA(isA<PlannedException>()),
      );
    });
  }

  group('the person\'s choices', () {
    test('skip, cancel and reopen', () {
      final id = rent();

      plans.skip(id, day(2026, 11, 30));
      expect(november().status, OccurrenceStatus.skipped);
      plans.reopen(id, day(2026, 11, 30));
      expect(november().status, OccurrenceStatus.upcoming);
      plans.cancel(id, day(2026, 11, 30));
      expect(november().status, OccurrenceStatus.cancelled);
    });

    test('one with money paid can\'t be skipped', () {
      final id = rent();
      plans.settle(
        planId: id,
        dueOn: day(2026, 11, 30),
        transactionId: pay(1000),
        amountMinor: 1000,
      );

      expect(
        () => plans.skip(id, day(2026, 11, 30)),
        throwsA(isA<PlannedException>()),
      );
    });

    test('one occurrence can be for a different amount', () {
      final id = rent();

      plans.setAmount(id, day(2026, 11, 30), 120000);
      expect(november().expectedMinor, 120000);
      expect(plans.occurrence(id, day(2026, 12, 31)).expectedMinor, 150000);
    });
  });

  group('changing the plan', () {
    test('a new schedule changes only what\'s due from then on', () {
      final id = rent();
      plans.settle(
        planId: id,
        dueOn: day(2026, 12, 31),
        transactionId: pay(150000),
        amountMinor: 150000,
      );

      plans.changeSchedule(
        id: id,
        from: day(2026, 12, 1),
        repeat: Repeat.monthly,
        amountMinor: 170000,
      );

      expect(plans.occurrence(id, day(2026, 11, 30)).expectedMinor, 150000);
      // Settled before the change, it keeps its own amount, and stays paid.
      final december = plans.occurrence(id, day(2026, 12, 31));
      expect(december.status, OccurrenceStatus.paid);
      expect(plans.occurrence(id, day(2027, 1, 1)).expectedMinor, 170000);
      expect(
        () => plans.occurrence(id, day(2027, 1, 31)),
        throwsA(isA<PlannedException>()),
      );
    });

    test('paused, nothing falls due until it\'s resumed', () {
      final id = rent();
      plans.pause(id);
      now = DateTime.utc(2027, 1, 15, 10);
      plans.resume(id);

      expect(
        plans
            .occurrences(from: day(2026, 10, 1), to: day(2027, 2, 28))
            .map((o) => o.dueOn),
        [day(2026, 10, 31), day(2027, 1, 31), day(2027, 2, 28)],
      );
    });

    test('archived, it leaves the list but keeps what was settled', () {
      final id = rent();
      plans.settle(
        planId: id,
        dueOn: day(2026, 10, 31),
        transactionId: pay(150000),
        amountMinor: 150000,
      );

      plans.archive(id);
      expect(plans.plans(), isEmpty);
      expect(
        plans
            .occurrences(
              from: day(2026, 1, 1),
              to: day(2027, 12, 31),
              planId: id,
            )
            .map((o) => o.dueOn),
        [day(2026, 10, 31)],
      );
    });

    test('a plan needs a name and an amount', () {
      expect(
        () =>
            plans.add(title: ' ', amountMinor: 1, firstDueOn: day(2026, 12, 1)),
        throwsA(isA<PlannedException>()),
      );
      expect(
        () => plans.add(
          title: 'Rent',
          amountMinor: 0,
          firstDueOn: day(2026, 12, 1),
        ),
        throwsA(isA<PlannedException>()),
      );
    });
  });

  test("a person's own Bills category isn't doubled", () {
    // As if they'd made it before the built-in one existed.
    database.db
      ..execute("DELETE FROM categories WHERE id = 'category:bills'")
      ..execute(
        "DELETE FROM ledger_accounts WHERE id = 'category_account:bills'",
      );
    ledger.createCategory(
      name: 'bills',
      kind: LedgerAccountKind.expense,
      iconKey: 'category',
    );

    for (final statement in schemaV18.where(
      (sql) => sql.contains('category_account:bills'),
    )) {
      database.db.execute(statement);
    }

    expect(
      ledger
          .categories(LedgerAccountKind.expense)
          .where((category) => category.name.toLowerCase() == 'bills'),
      hasLength(1),
    );
  });

  test('Subscriptions, Bills and Software are built in', () {
    final names = ledger
        .categories(LedgerAccountKind.expense)
        .map((category) => category.name)
        .toSet();

    expect(names, containsAll(['Subscriptions', 'Bills', 'Software']));
  });
}
