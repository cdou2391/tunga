import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/insights/month_bounds.dart';
import 'package:tunga/insights/to_spend.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_types.dart';

import '../support/test_database.dart';

const _housing = 'category:housing';
const _groceries = 'category:food';
const _fun = 'category:entertainment';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String bank;
  // Ten days left in November, today included.
  var now = DateTime(2026, 11, 21, 10);
  var keys = 0;

  setUp(() {
    now = DateTime(2026, 11, 21, 10);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 600000,
      openedAt: DateTime(2026, 1, 1),
    );
  });

  tearDown(() {
    database.dispose();
    monthStart = MonthStart.first;
  });

  ToSpendFigures rwf() => loadToSpend(
    ledger,
    now,
  ).currencies.firstWhere((c) => c.currency == 'RWF');

  String key() => 'key:${keys++}';

  String pay(
    int amount, {
    String? categoryId,
    String? accountId,
    DateTime? at,
  }) => ledger.recordManualPayment(
    accountId: accountId ?? bank,
    amountMinor: amount,
    categoryId: categoryId,
    counterpartyName: 'Test Shop',
    occurredAt: at ?? DateTime(2026, 11, 21, 9),
    idempotencyKey: key(),
  );

  String rentPlan({int amount = 150000}) => ledger.plans.add(
    title: 'Rent',
    amountMinor: amount,
    firstDueOn: DateTime(2026, 11, 25),
    categoryId: _housing,
    repeat: Repeat.monthly,
  );

  String essential(String name, int limit, List<String> categories) =>
      ledger.budgets.create(
        name: name,
        currency: 'RWF',
        amountMinor: limit,
        categoryIds: categories,
        kind: BudgetKind.essential,
      );

  void reserve(int amount, {String? accountId}) {
    final goal = ledger.goals.create(
      name: 'Test goal ${keys++}',
      targetMinor: 1000000,
      currency: 'RWF',
    );
    ledger.goals.allocate(
      goalId: goal,
      accountId: accountId ?? bank,
      amountMinor: amount,
      operationId: key(),
    );
  }

  /// The plan's worked example: 600,000 recorded, 80,000 for goals, rent
  /// 150,000 and a loan installment 50,000 due, essential Housing 180,000
  /// with the rent in it, essential Groceries 100,000, a 50,000 cushion.
  String example() {
    reserve(80000);
    final rent = rentPlan();
    final loan = ledger.addLoan(
      name: 'Phone loan',
      lender: 'Test Lender',
      currency: 'RWF',
      outstandingMinor: 300000,
    );
    ledger.setLoanInstallments(
      loanId: loan,
      amountMinor: 50000,
      firstDueOn: DateTime(2026, 11, 28),
    );
    final housing = essential('Housing', 180000, [_housing]);
    ledger.budgets.includePlan(housing, rent);
    essential('Groceries', 100000, [_groceries]);
    ledger.cushions.set('RWF', 50000);
    return rent;
  }

  group("the plan's example", () {
    test('is 140,000 to spend, 14,000 a day over ten days', () {
      example();
      final figures = rwf();

      expect(figures.recordedMinor, 600000);
      expect(figures.goalsMinor, 80000);
      expect(figures.commitmentsMinor, 200000);
      expect(figures.overdueMinor, 0);
      expect(figures.essentialMinor, 30000 + 100000);
      expect(figures.cushionMinor, 50000);
      expect(figures.spendableMinor, 140000);
      expect(figures.shortfallMinor, 0);
      expect(figures.daysLeft, 10);
      expect(figures.dailyMinor, 14000);
      expect(figures.isProvisional, isFalse);
    });

    test('paying part of the rent leaves it at 140,000', () {
      final rent = example();
      final paid = pay(50000, categoryId: _housing);
      ledger.plans.settle(
        planId: rent,
        dueOn: DateTime(2026, 11, 25),
        transactionId: paid,
        amountMinor: 50000,
      );
      final figures = rwf();

      expect(figures.recordedMinor, 550000);
      expect(figures.commitmentsMinor, 150000);
      final housing = figures.essentials.firstWhere(
        (e) => e.budget.name == 'Housing',
      );
      expect(housing.remainingMinor, 130000);
      expect(housing.linkedOutstandingMinor, 100000);
      expect(housing.extraMinor, 30000);
      expect(figures.spendableMinor, 140000);
    });
  });

  group('money already moved counts once', () {
    test('a payment lowers recorded money only', () {
      ledger.cushions.set('RWF', 0);
      final before = rwf().spendableMinor!;
      pay(10000, categoryId: _fun);

      expect(rwf().spendableMinor, before - 10000);
    });

    test('spending from an essential budget uses what it set aside', () {
      essential('Groceries', 100000, [_groceries]);
      final before = rwf().spendableMinor!;
      pay(10000, categoryId: _groceries);

      expect(rwf().essentialMinor, 90000);
      expect(rwf().spendableMinor, before);
    });

    test('income counts when it arrives, never before', () {
      ledger.plans.add(
        title: 'Salary',
        amountMinor: 900000,
        firstDueOn: DateTime(2026, 11, 25),
        direction: PlanDirection.income,
      );
      ledger.addLoan(
        name: 'Lent to a friend',
        lender: 'Test Friend',
        currency: 'RWF',
        outstandingMinor: 40000,
        direction: LoanDirection.lent,
      );
      expect(rwf().recordedMinor, 600000);
      expect(rwf().commitmentsMinor, 0);

      ledger.recordIncome(
        accountId: bank,
        amountMinor: 900000,
        occurredAt: DateTime(2026, 11, 21, 8),
        idempotencyKey: key(),
      );
      expect(rwf().recordedMinor, 1500000);
    });

    test('a transfer between accounts costs only its fee; to savings, all', () {
      final wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        openingBalanceMinor: 0,
        openedAt: DateTime(2026, 1, 1),
      );
      final savings = ledger.createAccount(
        name: 'Savings',
        type: TrackedAccountType.savings,
        institution: 'Made up',
        openingBalanceMinor: 0,
        openedAt: DateTime(2026, 1, 1),
      );
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 100000,
        feeMinor: 500,
        occurredAt: DateTime(2026, 11, 21, 8),
        idempotencyKey: key(),
      );
      expect(rwf().recordedMinor, 599500);
      expect(rwf().accountCount, 2);

      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: savings,
        amountMinor: 200000,
        occurredAt: DateTime(2026, 11, 21, 8),
        idempotencyKey: key(),
      );
      expect(rwf().recordedMinor, 399500);
    });

    test('an account below zero lowers the total and says so', () {
      ledger.createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: -5000,
        openedAt: DateTime(2026, 1, 1),
      );

      expect(rwf().recordedMinor, 595000);
      expect(rwf().issues, contains(ToSpendIssue.negativeBalance));
    });
  });

  group('goals', () {
    test("reserved in a spending account counts; in savings, it doesn't", () {
      final savings = ledger.createAccount(
        name: 'Savings',
        type: TrackedAccountType.savings,
        institution: 'Made up',
        openingBalanceMinor: 300000,
        openedAt: DateTime(2026, 1, 1),
      );
      reserve(80000);
      reserve(200000, accountId: savings);

      expect(rwf().goalsMinor, 80000);
      expect(rwf().recordedMinor, 600000);
    });

    test('more reserved than the balance counts as the balance, once', () {
      final wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        openingBalanceMinor: 50000,
        openedAt: DateTime(2026, 1, 1),
      );
      reserve(40000, accountId: wallet);
      reserve(10000, accountId: wallet);
      pay(30000, accountId: wallet);

      expect(rwf().goalsMinor, 20000);
      expect(rwf().issues, contains(ToSpendIssue.underfundedGoals));
    });

    test('goals and planned payments together are both set aside', () {
      reserve(80000);
      rentPlan();

      expect(rwf().goalsMinor, 80000);
      expect(rwf().commitmentsMinor, 150000);
      expect(rwf().issues, contains(ToSpendIssue.goalsAndPlans));
    });
  });

  group('planned payments', () {
    test('only what falls in this cycle, and overdue once', () {
      ledger.plans.add(
        title: 'Water',
        amountMinor: 8000,
        firstDueOn: DateTime(2026, 10, 15),
        repeat: Repeat.monthly,
      );
      ledger.plans.add(
        title: 'Gym',
        amountMinor: 5000,
        firstDueOn: DateTime(2026, 11, 3),
        repeat: Repeat.weekly,
      );
      final figures = rwf();

      // Water for October and November, both overdue; December's isn't due.
      expect(figures.overdueMinor, 8000 * 2 + 5000 * 3);
      // The gym on 24 Nov.
      expect(figures.dueMinor, 5000);
      expect(figures.commitments, hasLength(6));
    });

    test('a loan installment counts once, as its plan', () {
      final loan = ledger.addLoan(
        name: 'Car loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 2000000,
        installmentMinor: 120000,
      );
      expect(rwf().commitmentsMinor, 0);

      ledger.setLoanInstallments(
        loanId: loan,
        amountMinor: 120000,
        firstDueOn: DateTime(2026, 11, 30),
      );
      expect(rwf().commitmentsMinor, 120000);
    });

    test('more set aside than recorded is a shortfall', () {
      rentPlan(amount: 700000);
      ledger.cushions.set('RWF', 0);

      expect(rwf().spendableMinor, 0);
      expect(rwf().shortfallMinor, 100000);
      expect(rwf().dailyMinor, 0);
    });
  });

  group('budgets', () {
    test("a discretionary budget's rest isn't set aside; its plan is", () {
      final fun = ledger.budgets.create(
        name: 'Fun',
        currency: 'RWF',
        amountMinor: 50000,
        categoryIds: [_fun],
      );
      final concert = ledger.plans.add(
        title: 'Concert',
        amountMinor: 20000,
        firstDueOn: DateTime(2026, 11, 27),
        categoryId: _fun,
      );
      ledger.budgets.includePlan(fun, concert);

      expect(rwf().essentials, isEmpty);
      expect(rwf().commitmentsMinor, 20000);
      expect(rwf().issues, contains(ToSpendIssue.noEssentialBudgets));
    });

    test('a group sets aside one remainder, offset once', () {
      final household = essential('Household', 200000, [
        'category:utilities',
        'category:airtime',
      ]);
      for (final (title, amount, category) in [
        ('Electricity', 70000, 'category:utilities'),
        ('Internet', 40000, 'category:airtime'),
      ]) {
        ledger.budgets.includePlan(
          household,
          ledger.plans.add(
            title: title,
            amountMinor: amount,
            firstDueOn: DateTime(2026, 11, 26),
            categoryId: category,
          ),
        );
      }
      pay(20000, categoryId: 'category:utilities');

      final figures = rwf();
      expect(figures.essentialMinor, 70000);
      // Plans 110,000 plus 70,000 more: 180,000, not 290,000.
      expect(figures.commitmentsMinor + figures.essentialMinor!, 180000);
    });

    test('an over-budget essential budget sets nothing more aside', () {
      essential('Groceries', 10000, [_groceries]);
      pay(25000, categoryId: _groceries);

      expect(rwf().essentialMinor, 0);
    });

    test('a missing rate makes the figure unavailable, not too high', () {
      essential('Groceries', 100000, [_groceries]);
      final card = ledger.createAccount(
        name: 'Card',
        type: TrackedAccountType.prepaidCard,
        currency: 'USD',
        openingBalanceMinor: 10000,
        openedAt: DateTime(2026, 1, 1),
      );
      pay(500, categoryId: _groceries, accountId: card);

      expect(rwf().isAvailable, isFalse);
      expect(rwf().spendableMinor, isNull);
      expect(rwf().issues, contains(ToSpendIssue.missingRates));
    });
  });

  group('currencies and cushions', () {
    test('each currency on its own, the reporting one first', () {
      ledger.createAccount(
        name: 'Card',
        type: TrackedAccountType.prepaidCard,
        currency: 'USD',
        openingBalanceMinor: 25000,
        openedAt: DateTime(2026, 1, 1),
      );
      ledger.cushions.set('USD', 5000);

      final currencies = loadToSpend(ledger, now).currencies;
      expect(currencies.map((c) => c.currency), ['RWF', 'USD']);
      expect(currencies.last.recordedMinor, 25000);
      expect(currencies.last.spendableMinor, 20000);
      expect(currencies.first.recordedMinor, 600000);
    });

    test('a cushion not set is provisional; set to zero is not', () {
      essential('Groceries', 100000, [_groceries]);
      expect(rwf().cushionMinor, isNull);
      expect(rwf().issues, contains(ToSpendIssue.missingCushion));
      expect(rwf().isProvisional, isTrue);

      ledger.cushions.set('RWF', 0);
      expect(rwf().cushionMinor, 0);
      expect(rwf().isProvisional, isFalse);

      ledger.cushions.set('RWF', null);
      expect(rwf().cushionMinor, isNull);
      expect(() => ledger.cushions.set('RWF', -1), throwsArgumentError);
    });
  });

  group('days left', () {
    test('count today, to the end of the cycle', () {
      now = DateTime(2026, 11, 30, 22);
      expect(loadToSpend(ledger, now).daysLeft, 1);
      now = DateTime(2027, 2, 1, 9);
      expect(loadToSpend(ledger, now).daysLeft, 28);
    });

    test('from the 25th, the cycle ends on the 24th', () {
      monthStart = MonthStart.payday;
      now = DateTime(2026, 11, 24, 20);
      expect(loadToSpend(ledger, now).daysLeft, 1);
      now = DateTime(2026, 11, 25, 8);
      expect(loadToSpend(ledger, now).daysLeft, 30);
    });
  });

  test('working it out changes nothing', () {
    example();
    final worth = ledger.netWorth();
    final entries = database.db
        .select('SELECT count(*) AS n FROM ledger_entries')
        .single['n'];

    loadToSpend(ledger, now);

    expect(ledger.netWorth(), worth);
    expect(
      database.db
          .select('SELECT count(*) AS n FROM ledger_entries')
          .single['n'],
      entries,
    );
  });

  group("today's budget", () {
    // 600,000 less a 100,000 cushion: 500,000 over ten days.
    setUp(() => ledger.cushions.set('RWF', 100000));

    test('starts the day as a share of what is safe to spend', () {
      final figures = rwf();

      expect(figures.dailyMinor, 50000);
      expect(figures.spentTodayMinor, 0);
      expect(figures.leftTodayMinor, 50000);
    });

    test("spending comes off today's budget in full", () {
      pay(5000, categoryId: _fun);
      final figures = rwf();

      expect(figures.spentTodayMinor, 5000);
      expect(figures.dailyMinor, 50000);
      expect(figures.leftTodayMinor, 45000);
      // The rest of the cycle has 5,000 less.
      expect(figures.spendableMinor, 495000);
    });

    test('spending more than it says how much over', () {
      pay(60000, categoryId: _fun);

      expect(rwf().leftTodayMinor, -10000);
    });

    test("yesterday's spending is shared over the days left", () {
      pay(50000, categoryId: _fun, at: DateTime(2026, 11, 20, 18));
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      expect(figures.dailyMinor, 45000);
    });

    test('the next day starts again', () {
      pay(5000, categoryId: _fun);
      now = DateTime(2026, 11, 22, 8);
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      // 495,000 over the nine days left.
      expect(figures.dailyMinor, 55000);
      expect(figures.leftTodayMinor, 55000);
    });

    test('an essential budget covers its own spending', () {
      essential('Food', 100000, [_groceries]);
      // 400,000 over ten days.
      expect(rwf().dailyMinor, 40000);

      pay(5000, categoryId: _groceries);
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      expect(figures.leftTodayMinor, 40000);
    });

    test('spending past an essential budget comes off today', () {
      essential('Food', 100000, [_groceries]);

      pay(110000, categoryId: _groceries);
      final figures = rwf();

      expect(figures.spentTodayMinor, 10000);
      expect(figures.dailyMinor, 40000);
      expect(figures.leftTodayMinor, 30000);
    });

    test('a planned payment paid today was already set aside', () {
      final rent = rentPlan();
      // 350,000 over ten days.
      expect(rwf().dailyMinor, 35000);

      final paid = pay(150000, categoryId: _housing);
      ledger.plans.settle(
        planId: rent,
        dueOn: DateTime(2026, 11, 25),
        transactionId: paid,
        amountMinor: 150000,
      );
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      expect(figures.leftTodayMinor, 35000);
    });

    test('money received today is shared over the days left', () {
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 100000,
        idempotencyKey: key(),
        occurredAt: DateTime(2026, 11, 21, 9),
      );
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      expect(figures.dailyMinor, 60000);
    });

    test('a payment reversed the same day spends nothing', () {
      final paid = pay(30000, categoryId: _fun);
      ledger.reverse(
        transactionId: paid,
        idempotencyKey: key(),
        occurredAt: DateTime(2026, 11, 21, 9, 30),
      );
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      expect(figures.dailyMinor, 50000);
      expect(figures.leftTodayMinor, 50000);
    });

    test('part refunded the same day counts what is left of it', () {
      final paid = pay(20000, categoryId: _fun);
      ledger.refund(
        transactionId: paid,
        idempotencyKey: key(),
        amountMinor: 5000,
        occurredAt: DateTime(2026, 11, 21, 9, 30),
      );
      final figures = rwf();

      expect(figures.spentTodayMinor, 15000);
      expect(figures.dailyMinor, 50000);
      expect(figures.leftTodayMinor, 35000);
    });

    test("an earlier day's payment reversed today is money back", () {
      final paid = pay(50000, categoryId: _fun, at: DateTime(2026, 11, 20, 9));
      expect(rwf().dailyMinor, 45000);

      ledger.reverse(
        transactionId: paid,
        idempotencyKey: key(),
        occurredAt: DateTime(2026, 11, 21, 9, 30),
      );
      final figures = rwf();

      // Shared over the ten days left, like money received.
      expect(figures.spentTodayMinor, 0);
      expect(figures.dailyMinor, 50000);
      expect(figures.leftTodayMinor, 50000);
    });

    test('moving money between accounts spends nothing', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'Made up',
        openingBalanceMinor: 0,
        openedAt: DateTime(2026, 1, 1),
      );
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 20000,
        idempotencyKey: key(),
        occurredAt: DateTime(2026, 11, 21, 9),
      );
      final figures = rwf();

      expect(figures.spentTodayMinor, 0);
      expect(figures.leftTodayMinor, 50000);
    });
  });
}
