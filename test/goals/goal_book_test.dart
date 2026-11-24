import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/goals/goal_book.dart';
import 'package:ranga/goals/goal_calculations.dart';
import 'package:ranga/goals/goal_types.dart';
import 'package:ranga/insights/insights_data.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late GoalBook goals;
  late DateTime now;
  var key = 0;

  setUp(() {
    now = DateTime.utc(2026, 11, 25, 8);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    goals = ledger.goals;
  });

  tearDown(() => database.dispose());

  String op() => 'op:${key++}';

  String account(
    String name, {
    TrackedAccountType type = TrackedAccountType.bank,
    int balance = 500000,
    String currency = 'RWF',
    bool counts = true,
  }) => ledger.createAccount(
    name: name,
    type: type,
    currency: currency,
    institution: 'Made up',
    openingBalanceMinor: balance,
    countsInNetWorth: counts,
    openedAt: DateTime.utc(2026, 9, 1),
  );

  String goal(String name, {int target = 500000, String currency = 'RWF'}) =>
      goals.create(name: name, targetMinor: target, currency: currency);

  void reserve(String goalId, String accountId, int amount) => goals.allocate(
    goalId: goalId,
    accountId: accountId,
    amountMinor: amount,
    operationId: op(),
  );

  String use(String goalId, String accountId, int amount, {String? payment}) {
    final id = op();
    goals.use(
      goalId: goalId,
      accountId: accountId,
      amountMinor: amount,
      operationId: id,
      transactionId: payment,
    );
    return id;
  }

  String pay(String accountId, int amount, {int fee = 0}) =>
      ledger.recordManualPayment(
        accountId: accountId,
        amountMinor: amount,
        feeMinor: fee,
        categoryId: 'category:shopping',
        counterpartyName: 'Shop',
        idempotencyKey: op(),
        occurredAt: now,
      );

  GoalProgress progress(String id) => goals.load().of(id)!;
  AccountFunding funding(String id) => goals.load().funding[id]!;

  Matcher refuses(GoalErrorCode code) =>
      throwsA(isA<GoalException>().having((e) => e.code, 'code', code));

  /// Everything financial, to show goals leave it alone.
  List<Object?> books() => [
    for (final table in [
      'transactions',
      'ledger_entries',
      'ledger_accounts',
      'tracked_accounts',
      'loans',
      'planned_settlements',
      'transaction_conversions',
    ])
      database.db.select('SELECT * FROM $table').rows.toString(),
    ledger.netWorth().toString(),
    ledger.totalBalance().toString(),
    ledger.activities().length,
    loadInsights(
      ledger: ledger,
      month: DateTime(2026, 11),
      now: DateTime(2026, 11, 25),
      currency: 'RWF',
      firstTransactionAt: ledger.firstTransactionAt(),
    ).figures.parts.length,
  ];

  group('reserving', () {
    test('leaves the balance, and says what is free', () {
      final bank = account('Bank', balance: 600000);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 200000);

      expect(ledger.balanceOf(bank), 600000);
      final here = funding(bank);
      expect(here.balanceMinor, 600000);
      expect(here.reservedMinor, 200000);
      expect(here.backedMinor, 200000);
      expect(here.unallocatedMinor, 400000);
      expect(here.shortfallMinor, 0);
      expect(progress(laptop).reservedMinor, 200000);
      expect(progress(laptop).progress, const MinorRange.exactly(200000));
      expect(progress(laptop).percent, const MinorRange.exactly(40));
      expect(progress(laptop).remaining, const MinorRange.exactly(300000));
    });

    test('takes the five kinds of account, and no others', () {
      final laptop = goal('Laptop');
      for (final type in goalAccountTypes) {
        reserve(laptop, account(type.name, type: type), 1000);
      }
      for (final type in TrackedAccountType.values) {
        if (goalAccountTypes.contains(type)) continue;
        final id = account(type.name, type: type);
        expect(
          () => reserve(laptop, id, 1000),
          refuses(GoalErrorCode.accountNotEligible),
          reason: type.name,
        );
      }
      expect(progress(laptop).reservedMinor, 5000);
    });

    test('refuses a loan\'s own account', () {
      final laptop = goal('Laptop');
      final loan = ledger.addLoan(
        name: 'Loan',
        lender: 'Lender',
        currency: 'RWF',
        outstandingMinor: 1000,
      );
      expect(
        () => reserve(laptop, 'loan:$loan', 100),
        refuses(GoalErrorCode.accountNotEligible),
      );
    });

    test('refuses an archived account, or one left out of net worth', () {
      final laptop = goal('Laptop');
      final old = account('Old');
      ledger.archiveAccount(old);
      final other = account('Someone else\'s', counts: false);
      for (final id in [old, other]) {
        expect(
          () => reserve(laptop, id, 1000),
          refuses(GoalErrorCode.accountNotEligible),
        );
      }
    });

    test('refuses another currency', () {
      final dollars = account('Dollars', currency: 'USD');
      expect(
        () => reserve(goal('Laptop'), dollars, 100),
        refuses(GoalErrorCode.currencyMismatch),
      );
    });

    test('refuses more than is free, across goals', () {
      final bank = account('Bank', balance: 500000);
      final one = goal('One');
      final two = goal('Two');
      reserve(one, bank, 400000);
      expect(
        () => reserve(two, bank, 100001),
        refuses(GoalErrorCode.notEnoughAvailable),
      );
      reserve(two, bank, 100000);
      expect(funding(bank).unallocatedMinor, 0);
      expect(
        () => reserve(one, bank, 1),
        refuses(GoalErrorCode.notEnoughAvailable),
      );
    });

    test('refuses zero and an overdrawn account', () {
      final bank = account('Bank', balance: 1000);
      pay(bank, 3000);
      final laptop = goal('Laptop');
      expect(
        () => reserve(laptop, bank, 0),
        refuses(GoalErrorCode.invalidAmount),
      );
      expect(
        () => reserve(laptop, bank, 1),
        refuses(GoalErrorCode.notEnoughAvailable),
      );
      expect(funding(bank).usableMinor, 0);
    });

    test('the same tap twice reserves once', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      for (var i = 0; i < 2; i++) {
        goals.allocate(
          goalId: laptop,
          accountId: bank,
          amountMinor: 300000,
          operationId: 'tap',
        );
      }
      expect(progress(laptop).reservedMinor, 300000);
    });

    test('several times from one account, and from several', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 1000);
      reserve(laptop, bank, 2000);
      reserve(laptop, cash, 4000);
      expect(progress(laptop).reservedMinor, 7000);
      expect(progress(laptop).allocations, hasLength(2));
      expect(goals.history(laptop), hasLength(3));
      expect(goals.reservedIn(bank), (minor: 3000, goals: 1));
    });
  });

  group('releasing', () {
    test('lowers progress and is not usage', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 300000);
      goals.release(
        goalId: laptop,
        accountId: bank,
        amountMinor: 100000,
        operationId: op(),
      );
      expect(progress(laptop).progress, const MinorRange.exactly(200000));
      expect(progress(laptop).usedMinor, 0);
      expect(funding(bank).unallocatedMinor, 300000);
    });

    test('can\'t go past what that goal reserved there', () {
      final bank = account('Bank');
      final one = goal('One');
      final two = goal('Two');
      reserve(one, bank, 1000);
      reserve(two, bank, 5000);
      expect(
        () => goals.release(
          goalId: one,
          accountId: bank,
          amountMinor: 1001,
          operationId: op(),
        ),
        refuses(GoalErrorCode.notEnoughReserved),
      );
    });
  });

  group('moving', () {
    test('changes the account, not the progress or the money', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 300000);
      final before = books();
      goals.move(
        goalId: laptop,
        fromAccountId: bank,
        toAccountId: cash,
        amountMinor: 120000,
        operationId: op(),
      );
      expect(books(), before);
      expect(progress(laptop).progress, const MinorRange.exactly(300000));
      expect(funding(bank).reservedMinor, 180000);
      expect(funding(cash).reservedMinor, 120000);
      final move = goals.history(laptop).first;
      expect(move.kind, GoalEventKind.move);
      expect(move.otherAccountId, cash);
    });

    test('needs room, the same currency and an eligible account', () {
      final bank = account('Bank');
      final small = account('Small', balance: 1000);
      final dollars = account('Dollars', currency: 'USD');
      final card = account('Card', type: TrackedAccountType.creditCard);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 300000);
      void moveTo(String to, [int amount = 2000]) => goals.move(
        goalId: laptop,
        fromAccountId: bank,
        toAccountId: to,
        amountMinor: amount,
        operationId: op(),
      );
      expect(() => moveTo(small), refuses(GoalErrorCode.notEnoughAvailable));
      expect(() => moveTo(dollars), refuses(GoalErrorCode.currencyMismatch));
      expect(() => moveTo(card), refuses(GoalErrorCode.accountNotEligible));
      expect(() => moveTo(bank), refuses(GoalErrorCode.sameAccount));
      expect(
        () => moveTo(small, 300001),
        refuses(GoalErrorCode.notEnoughReserved),
      );
      // Nothing half done.
      expect(funding(bank).reservedMinor, 300000);
      expect(goals.history(laptop), hasLength(1));
    });

    test('both sides or neither, if saving the second fails', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 300000);
      database.db.execute('''
        CREATE TEMP TRIGGER fails BEFORE INSERT ON goal_allocation_events
        WHEN NEW.leg = 2 BEGIN SELECT RAISE(ABORT, 'no'); END
      ''');
      expect(
        () => goals.move(
          goalId: laptop,
          fromAccountId: bank,
          toAccountId: cash,
          amountMinor: 1000,
          operationId: op(),
        ),
        throwsA(isA<SqliteException>()),
      );
      expect(funding(bank).reservedMinor, 300000);
      expect(funding(cash).reservedMinor, 0);
    });

    test('a real transfer doesn\'t move a reservation', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash, balance: 0);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 500000);
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: cash,
        amountMinor: 200000,
        idempotencyKey: op(),
      );
      expect(funding(bank).reservedMinor, 500000);
      expect(funding(bank).shortfallMinor, 200000);
      expect(progress(laptop).progress, const MinorRange.exactly(300000));
      goals.move(
        goalId: laptop,
        fromAccountId: bank,
        toAccountId: cash,
        amountMinor: 200000,
        operationId: op(),
      );
      expect(progress(laptop).isUnderfunded, isFalse);
      expect(progress(laptop).progress, const MinorRange.exactly(500000));
    });
  });

  group('a balance that falls', () {
    test('one goal: exactly what\'s left backs it, and it recovers', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 400000);
      pay(bank, 200000);

      final short = progress(laptop);
      expect(short.reservedMinor, 400000);
      expect(short.backed, const MinorRange.exactly(300000));
      expect(short.isUnderfunded, isTrue);
      expect(short.isUncertain, isFalse);
      expect(short.usedMinor, 0, reason: 'spending isn\'t usage by itself');
      expect(short.progress, const MinorRange.exactly(300000));
      expect(short.percent, const MinorRange.exactly(60));

      ledger.recordIncome(
        accountId: bank,
        amountMinor: 100000,
        idempotencyKey: op(),
      );
      expect(progress(laptop).isUnderfunded, isFalse);
      expect(progress(laptop).progress, const MinorRange.exactly(400000));
      expect(goals.history(laptop), hasLength(1));
    });

    test('two goals: the account is short, and neither is picked', () {
      final bank = account('Bank', balance: 700000);
      final a = goal('A');
      final b = goal('B');
      reserve(a, bank, 400000);
      reserve(b, bank, 200000);
      pay(bank, 200000);

      expect(funding(bank).shortfallMinor, 100000);
      expect(progress(a).backed, const MinorRange(300000, 400000));
      expect(progress(b).backed, const MinorRange(100000, 200000));
      expect(progress(a).progress, const MinorRange(300000, 400000));
      expect(progress(a).percent, const MinorRange(60, 80));
      expect(progress(a).remaining, const MinorRange(100000, 200000));
      for (final id in [a, b]) {
        expect(progress(id).isUnderfunded, isTrue);
        expect(progress(id).isUncertain, isTrue);
        expect(progress(id).allocations.single.isShared, isTrue);
      }
      expect(
        () => reserve(a, bank, 1),
        refuses(GoalErrorCode.notEnoughAvailable),
      );

      // Releasing from one settles both.
      goals.release(
        goalId: b,
        accountId: bank,
        amountMinor: 100000,
        operationId: op(),
      );
      expect(progress(a).backed, const MinorRange.exactly(400000));
      expect(progress(b).backed, const MinorRange.exactly(100000));
      expect(progress(a).isUnderfunded, isFalse);
    });

    test('moving out of a short account settles it', () {
      final bank = account('Bank', balance: 600000);
      final cash = account('Cash', type: TrackedAccountType.cash);
      final a = goal('A');
      final b = goal('B');
      reserve(a, bank, 400000);
      reserve(b, bank, 200000);
      pay(bank, 100000);
      goals.move(
        goalId: a,
        fromAccountId: bank,
        toAccountId: cash,
        amountMinor: 100000,
        operationId: op(),
      );
      expect(progress(a).isUnderfunded, isFalse);
      expect(progress(b).isUnderfunded, isFalse);
    });

    test('only the goals in that account are flagged', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash);
      final a = goal('A');
      final b = goal('B');
      reserve(a, bank, 500000);
      reserve(b, cash, 1000);
      pay(bank, 1);
      expect(progress(a).isUnderfunded, isTrue);
      expect(progress(b).needsAttention, isFalse);
    });

    test('for any amounts, the ranges hold', () {
      for (var usable = 0; usable <= 12; usable++) {
        for (var mine = 1; mine <= 6; mine++) {
          for (var others = 0; others <= 6; others++) {
            final here = AccountFunding(
              account: TrackedAccount(
                id: 'a',
                name: 'A',
                kind: LedgerAccountKind.asset,
                type: TrackedAccountType.bank,
                currency: 'RWF',
                balanceMinor: usable,
              ),
              reservedMinor: mine + others,
            );
            final range = backedRange(here, mine);
            final reason = '$usable $mine $others';
            expect(range.min, greaterThanOrEqualTo(0), reason: reason);
            expect(range.min, lessThanOrEqualTo(range.max), reason: reason);
            expect(range.max, lessThanOrEqualTo(mine), reason: reason);
            expect(range.max, lessThanOrEqualTo(usable), reason: reason);
            if (here.shortfallMinor == 0) {
              expect(range, MinorRange.exactly(mine), reason: reason);
            }
            if (others == 0) expect(range.isExact, isTrue, reason: reason);
            // The least of one leaves the most of the others, and adds up.
            if (others > 0) {
              expect(
                range.min + backedRange(here, others).max,
                here.backedMinor,
                reason: reason,
              );
            }
          }
        }
      }
    });
  });

  group('using money', () {
    test('keeps the progress the same', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 400000);
      final payment = pay(bank, 300000);
      use(laptop, bank, 300000, payment: payment);

      final after = progress(laptop);
      expect(after.reservedMinor, 100000);
      expect(after.backed, const MinorRange.exactly(100000));
      expect(after.usedMinor, 300000);
      expect(after.progress, const MinorRange.exactly(400000));
      expect(after.percent, const MinorRange.exactly(80));
      expect(after.isUnderfunded, isFalse);
      expect(ledger.balanceOf(bank), 200000);
    });

    test('a payment posted first leaves it short until it\'s used', () {
      final bank = account('Bank', balance: 400000);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 400000);
      final payment = pay(bank, 300000);
      expect(progress(laptop).isUnderfunded, isTrue);
      use(laptop, bank, 300000, payment: payment);
      expect(progress(laptop).isUnderfunded, isFalse);
      expect(progress(laptop).progress, const MinorRange.exactly(400000));
    });

    test('without a payment is what the person says, and can be linked', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 100000);
      final usage = use(laptop, bank, 60000);
      expect(progress(laptop).usages.single.isLinked, isFalse);
      expect(progress(laptop).usedMinor, 60000);

      final payment = pay(bank, 60000);
      final before = books();
      goals.linkUsage(operationId: usage, transactionId: payment);
      expect(books(), before);
      expect(progress(laptop).usages.single.transactionId, payment);
      expect(progress(laptop).usedMinor, 60000);
      expect(
        () => goals.linkUsage(operationId: usage, transactionId: payment),
        refuses(GoalErrorCode.paymentAlreadyCounted),
      );
    });

    test('counts a payment once, across goals', () {
      final bank = account('Bank');
      final a = goal('A');
      final b = goal('B');
      reserve(a, bank, 100000);
      reserve(b, bank, 100000);
      final payment = pay(bank, 200000);
      use(a, bank, 50000, payment: payment);
      for (final id in [a, b]) {
        expect(
          () => use(id, bank, 50000, payment: payment),
          refuses(GoalErrorCode.paymentAlreadyCounted),
        );
      }
      // The refused use left nothing behind.
      expect(progress(b).usages, isEmpty);
      expect(progress(b).reservedMinor, 100000);
      expect(goals.payments(bank), isEmpty);
    });

    test('takes a payment\'s fee, but no more than it took', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 200000);
      final payment = pay(bank, 100000, fee: 500);
      expect(goals.payments(bank).single.paidMinor, 100500);
      expect(
        () => use(laptop, bank, 100501, payment: payment),
        refuses(GoalErrorCode.paymentNotEligible),
      );
      use(laptop, bank, 100500, payment: payment);
      expect(progress(laptop).usedMinor, 100500);
    });

    test('only with a payment out of that account', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash);
      final laptop = goal('Laptop');
      reserve(laptop, bank, 200000);
      final elsewhere = pay(cash, 1000);
      final income = ledger.recordIncome(
        accountId: bank,
        amountMinor: 1000,
        idempotencyKey: op(),
      );
      final transfer = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: cash,
        amountMinor: 1000,
        idempotencyKey: op(),
      );
      final reversed = pay(bank, 1000);
      final reversal = ledger.reverse(
        transactionId: reversed,
        idempotencyKey: op(),
      );
      final refunded = pay(bank, 2000);
      ledger.refund(
        transactionId: refunded,
        amountMinor: 500,
        idempotencyKey: op(),
      );
      final review = pay(bank, 1000);
      database.db.execute(
        "INSERT INTO message_reviews (transaction_id, flagged_at) "
        "VALUES (?, '2026-11-25T00:00:00.000Z')",
        [review],
      );
      for (final id in [
        elsewhere,
        income,
        transfer,
        reversed,
        reversal,
        refunded,
        review,
        'nothing',
      ]) {
        expect(
          () => use(laptop, bank, 500, payment: id),
          refuses(GoalErrorCode.paymentNotEligible),
        );
      }
      expect(goals.payments(bank), isEmpty);
      expect(progress(laptop).reservedMinor, 200000);
    });

    test('can\'t go past what\'s reserved', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 1000);
      expect(
        () => use(laptop, bank, 1001),
        refuses(GoalErrorCode.notEnoughReserved),
      );
    });
  });

  group('a payment that comes back', () {
    test('in full: nothing counts as used, and it isn\'t reserved again', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 400000);
      final payment = pay(bank, 300000);
      final usage = use(laptop, bank, 300000, payment: payment);
      ledger.reverse(transactionId: payment, idempotencyKey: op());

      final after = progress(laptop);
      expect(after.usedMinor, 0);
      expect(after.reservedMinor, 100000);
      expect(after.progress, const MinorRange.exactly(100000));
      expect(after.usages.single.isReturned, isTrue);
      expect(after.needsAttention, isTrue);
      expect(funding(bank).unallocatedMinor, 400000);
      // Reserved again by the person, not by undoing.
      expect(
        () => goals.undoUse(usageOperationId: usage, operationId: op()),
        refuses(GoalErrorCode.cannotUndo),
      );
      reserve(laptop, bank, 300000);
      expect(progress(laptop).progress, const MinorRange.exactly(400000));
    });

    test('in part: the rest still counts', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 300000);
      final payment = pay(bank, 300000);
      use(laptop, bank, 300000, payment: payment);
      ledger.refund(
        transactionId: payment,
        amountMinor: 120000,
        idempotencyKey: op(),
      );
      expect(progress(laptop).usedMinor, 180000);
      reserve(laptop, bank, 120000);
      expect(progress(laptop).progress, const MinorRange.exactly(300000));
    });

    test('in part, with the rest of it still covering the usage', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 100000);
      final payment = pay(bank, 300000);
      use(laptop, bank, 100000, payment: payment);
      ledger.refund(
        transactionId: payment,
        amountMinor: 150000,
        idempotencyKey: op(),
      );
      expect(progress(laptop).usedMinor, 100000);
    });

    test('with its fee', () {
      final bank = account('Bank');
      final laptop = goal('Laptop');
      reserve(laptop, bank, 100500);
      final payment = pay(bank, 100000, fee: 500);
      use(laptop, bank, 100500, payment: payment);
      ledger.refund(transactionId: payment, idempotencyKey: op());
      expect(progress(laptop).usedMinor, 0);
    });
  });

  group('undoing a use', () {
    test('reserves it again, once, and frees its payment', () {
      final bank = account('Bank');
      final a = goal('A');
      final b = goal('B');
      reserve(a, bank, 100000);
      reserve(b, bank, 100000);
      final payment = pay(bank, 60000);
      final usage = use(a, bank, 60000, payment: payment);
      goals.undoUse(usageOperationId: usage, operationId: op());

      expect(progress(a).reservedMinor, 100000);
      expect(progress(a).usedMinor, 0);
      expect(progress(a).progress, const MinorRange.exactly(100000));
      expect(
        () => goals.undoUse(usageOperationId: usage, operationId: op()),
        refuses(GoalErrorCode.cannotUndo),
      );
      use(b, bank, 60000, payment: payment);
      expect(progress(b).usedMinor, 60000);
    });

    test('needs the money to be free', () {
      final bank = account('Bank', balance: 100000);
      final a = goal('A');
      final b = goal('B');
      reserve(a, bank, 100000);
      final usage = use(a, bank, 100000);
      reserve(b, bank, 100000);
      expect(
        () => goals.undoUse(usageOperationId: usage, operationId: op()),
        refuses(GoalErrorCode.notEnoughAvailable),
      );
    });
  });

  group('an account that changes', () {
    for (final (name, change, back, issue) in [
      (
        'archived',
        (Ledger l, String id) => l.archiveAccount(id),
        (Ledger l, String id) => l.unarchiveAccount(id),
        GoalAccountIssue.archived,
      ),
      (
        'left out of net worth',
        (Ledger l, String id) => l.updateAccount(
          accountId: id,
          name: 'Bank',
          institution: 'Made up',
          countsInNetWorth: false,
        ),
        (Ledger l, String id) => l.updateAccount(
          accountId: id,
          name: 'Bank',
          institution: 'Made up',
          countsInNetWorth: true,
        ),
        GoalAccountIssue.leftOut,
      ),
    ]) {
      test('$name: kept, flagged, unbacked, and settled', () {
        final bank = account('Bank');
        final cash = account('Cash', type: TrackedAccountType.cash);
        final laptop = goal('Laptop');
        reserve(laptop, bank, 300000);
        change(ledger, bank);

        final after = progress(laptop);
        expect(after.reservedMinor, 300000);
        expect(after.backed, const MinorRange.exactly(0));
        expect(after.needsAttention, isTrue);
        expect(after.allocations.single.funding.issue, issue);
        expect(goals.history(laptop), hasLength(1));
        expect(
          () => reserve(laptop, bank, 1),
          refuses(GoalErrorCode.accountNotEligible),
        );

        goals.move(
          goalId: laptop,
          fromAccountId: bank,
          toAccountId: cash,
          amountMinor: 100000,
          operationId: op(),
        );
        goals.release(
          goalId: laptop,
          accountId: bank,
          amountMinor: 50000,
          operationId: op(),
        );
        final usage = use(laptop, bank, 50000);
        expect(
          () => goals.undoUse(usageOperationId: usage, operationId: op()),
          refuses(GoalErrorCode.accountNotEligible),
        );
        expect(progress(laptop).reservedMinor, 200000);

        back(ledger, bank);
        expect(progress(laptop).needsAttention, isFalse);
        expect(progress(laptop).backed, const MinorRange.exactly(200000));
      });
    }

    test('one with a goal\'s money can\'t be deleted', () {
      final bank = account('Bank');
      reserve(goal('Laptop'), bank, 1000);
      expect(
        () => database.db.execute(
          'DELETE FROM tracked_accounts WHERE ledger_account_id = ?',
          [bank],
        ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('a goal\'s life', () {
    test('needs a name and a target', () {
      expect(() => goal('  '), refuses(GoalErrorCode.nameRequired));
      expect(
        () => goal('Laptop', target: 0),
        refuses(GoalErrorCode.invalidAmount),
      );
    });

    test('is edited with an audit trail, keeping its history', () {
      final bank = account('Bank');
      final id = goal('Laptop');
      reserve(id, bank, 1000);
      goals.update(
        id: id,
        name: 'New laptop',
        targetMinor: 800000,
        currency: 'RWF',
        targetOn: DateTime(2027, 3, 1),
      );
      final after = goals.goal(id);
      expect(after.name, 'New laptop');
      expect(after.targetMinor, 800000);
      expect(after.targetOn, DateTime.utc(2027, 3, 1));
      expect(goals.history(id), hasLength(1));
      expect(
        database.db
            .select(
              "SELECT field FROM audit_log WHERE entity_type = 'goal' "
              'AND entity_id = ?',
              [id],
            )
            .map((row) => row['field']),
        unorderedEquals(['name', 'target_minor', 'target_on']),
      );
    });

    test('its currency changes only before money is reserved', () {
      final bank = account('Bank');
      final id = goal('Laptop');
      void inCurrency(String code) => goals.update(
        id: id,
        name: 'Laptop',
        targetMinor: 500000,
        currency: code,
      );
      inCurrency('USD');
      inCurrency('RWF');
      reserve(id, bank, 1000);
      goals.release(
        goalId: id,
        accountId: bank,
        amountMinor: 1000,
        operationId: op(),
      );
      expect(() => inCurrency('USD'), refuses(GoalErrorCode.currencyFixed));
    });

    test('pausing changes nothing about its money', () {
      final bank = account('Bank');
      final id = goal('Laptop');
      reserve(id, bank, 100000);
      goals.pause(id);
      expect(goals.goal(id).status, GoalStatus.paused);
      expect(progress(id).progress, const MinorRange.exactly(100000));
      reserve(id, bank, 1000);
      use(id, bank, 1000);
      goals.resume(id);
      expect(goals.goal(id).status, GoalStatus.active);
    });

    test('is completed by the person, once the target is there', () {
      final bank = account('Bank');
      final id = goal('Laptop', target: 300000);
      reserve(id, bank, 299999);
      expect(progress(id).percent, const MinorRange.exactly(99));
      expect(() => goals.complete(id), refuses(GoalErrorCode.targetNotReached));
      reserve(id, bank, 1);
      expect(progress(id).isTargetReached, isTrue);
      expect(goals.goal(id).status, GoalStatus.active);

      goals.complete(id);
      expect(goals.goal(id).completedAt, isNotNull);
      expect(progress(id).reservedMinor, 300000);
      expect(() => reserve(id, bank, 1), refuses(GoalErrorCode.wrongStatus));
      expect(
        () => goals.update(
          id: id,
          name: 'Laptop',
          targetMinor: 400000,
          currency: 'RWF',
        ),
        refuses(GoalErrorCode.wrongStatus),
      );

      // Using and releasing afterwards leave it completed.
      use(id, bank, 100000);
      goals.release(
        goalId: id,
        accountId: bank,
        amountMinor: 50000,
        operationId: op(),
      );
      expect(goals.goal(id).status, GoalStatus.completed);

      goals.reopen(id);
      expect(goals.goal(id).status, GoalStatus.active);
      expect(goals.goal(id).completedAt, isNull);
      reserve(id, bank, 50000);
    });

    test('isn\'t completed with money that may not be there', () {
      final bank = account('Bank', balance: 600000);
      final a = goal('A', target: 400000);
      final b = goal('B');
      reserve(a, bank, 400000);
      reserve(b, bank, 200000);
      pay(bank, 100000);
      expect(progress(a).progress, const MinorRange(300000, 400000));
      expect(() => goals.complete(a), refuses(GoalErrorCode.targetNotReached));
    });

    test('completed, then short: it stays completed, and flagged', () {
      final bank = account('Bank');
      final id = goal('Laptop', target: 500000);
      reserve(id, bank, 500000);
      goals.complete(id);
      pay(bank, 100000);
      expect(goals.goal(id).status, GoalStatus.completed);
      expect(progress(id).isUnderfunded, isTrue);
    });

    test('is archived with its money released together, or not at all', () {
      final bank = account('Bank');
      final cash = account('Cash', type: TrackedAccountType.cash);
      final id = goal('Laptop');
      reserve(id, bank, 1000);
      reserve(id, cash, 2000);
      expect(() => goals.archive(id), refuses(GoalErrorCode.stillReserved));
      expect(goals.goal(id).status, GoalStatus.active);
      expect(progress(id).reservedMinor, 3000);

      goals.archive(id, releaseReserved: true);
      expect(goals.goal(id).status, GoalStatus.archived);
      expect(progress(id).reservedMinor, 0);
      expect(goals.history(id), hasLength(4));
      expect(() => reserve(id, bank, 1), refuses(GoalErrorCode.wrongStatus));

      goals.restore(id);
      expect(goals.goal(id).status, GoalStatus.active);
      reserve(id, bank, 1);
    });
  });

  test('nothing a goal does touches the books', () {
    final bank = account('Bank');
    final cash = account('Cash', type: TrackedAccountType.cash);
    final payment = pay(bank, 40000, fee: 100);
    final before = books();

    final id = goal('Laptop', target: 100000);
    goals.update(id: id, name: 'Laptop 2', targetMinor: 90000, currency: 'RWF');
    reserve(id, bank, 80000);
    goals.move(
      goalId: id,
      fromAccountId: bank,
      toAccountId: cash,
      amountMinor: 20000,
      operationId: op(),
    );
    goals.release(
      goalId: id,
      accountId: cash,
      amountMinor: 5000,
      operationId: op(),
    );
    final usage = use(id, bank, 30000, payment: payment);
    goals.undoUse(usageOperationId: usage, operationId: op());
    final unlinked = use(id, bank, 30000);
    goals.linkUsage(operationId: unlinked, transactionId: payment);
    reserve(id, bank, 15000);
    goals.pause(id);
    goals.resume(id);
    goals.complete(id);
    goals.reopen(id);
    goals.archive(id, releaseReserved: true);
    goals.restore(id);

    expect(books(), before);
    expect(database.db.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('funding tells balance, reserved, backed, short and free apart', () {
    final bank = account('Bank', balance: 500000);
    final savings = account('Savings', type: TrackedAccountType.savings);
    account('Card', type: TrackedAccountType.creditCard);
    account('Shares', type: TrackedAccountType.investment);
    final id = goal('Laptop');
    reserve(id, bank, 400000);
    pay(bank, 200000);

    final byId = {for (final item in goals.funding()) item.accountId: item};
    expect(byId.keys, unorderedEquals([bank, savings]));
    final short = byId[bank]!;
    expect(
      [
        short.balanceMinor,
        short.reservedMinor,
        short.backedMinor,
        short.shortfallMinor,
        short.unallocatedMinor,
      ],
      [300000, 400000, 300000, 100000, 0],
    );
    expect(byId[savings]!.unallocatedMinor, 500000);
  });

  group('the database itself', () {
    late String bank;
    late String id;

    setUp(() {
      bank = account('Bank');
      id = goal('Laptop');
      reserve(id, bank, 1000);
    });

    void insert(
      String accountId,
      String kind,
      int amount, {
      int leg = 1,
      String? goalId,
      String? operationId,
      String? undoes,
    }) => database.db.execute(
      'INSERT INTO goal_allocation_events (operation_id, leg, goal_id, '
      'account_id, kind, amount_minor, undoes_operation_id, created_at) '
      "VALUES (?, ?, ?, ?, ?, ?, ?, 'x')",
      [operationId ?? op(), leg, goalId ?? id, accountId, kind, amount, undoes],
    );

    test('refuses events that make no sense', () {
      final dollars = account('Dollars', currency: 'USD');
      final card = account('Card', type: TrackedAccountType.creditCard);
      final loan = ledger.addLoan(
        name: 'Loan',
        lender: 'Lender',
        currency: 'RWF',
        outstandingMinor: 1000,
      );
      for (final (name, bad) in [
        ('release past zero', () => insert(bank, 'RELEASE', -1001)),
        ('positive release', () => insert(bank, 'RELEASE', 1)),
        ('negative allocate', () => insert(bank, 'ALLOCATE', -1)),
        ('zero', () => insert(bank, 'ALLOCATE', 0)),
        ('currency', () => insert(dollars, 'ALLOCATE', 1)),
        ('card', () => insert(card, 'ALLOCATE', 1)),
        ('loan', () => insert('loan:$loan', 'ALLOCATE', 1)),
        ('no goal', () => insert(bank, 'ALLOCATE', 1, goalId: 'none')),
        ('undo of nothing', () => insert(bank, 'UNDO_USE', 1, undoes: 'none')),
        ('undo without a use', () => insert(bank, 'UNDO_USE', 1)),
      ]) {
        expect(bad, throwsA(isA<SqliteException>()), reason: name);
      }
    });

    test('keeps events for good', () {
      for (final sql in [
        'UPDATE goal_allocation_events SET amount_minor = 5',
        'DELETE FROM goal_allocation_events',
        'DELETE FROM goals',
      ]) {
        expect(
          () => database.db.execute(sql),
          throwsA(isA<SqliteException>()),
          reason: sql,
        );
      }
    });

    test('links a payment to one use', () {
      final payment = pay(bank, 500);
      use(id, bank, 100, payment: payment);
      final second = use(id, bank, 100);
      expect(
        () => database.db.execute(
          'INSERT INTO goal_usage_links (id, operation_id, transaction_id, '
          "created_at) VALUES ('x', ?, ?, 'x')",
          [second, payment],
        ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  test('a goal and its money are there after a restart', () {
    final bank = account('Bank');
    final id = goal('Laptop');
    reserve(id, bank, 1000);
    database.reopen();
    final again = Ledger(database.db, now: () => now).goals;
    expect(again.load().of(id)!.reservedMinor, 1000);
  });
}
