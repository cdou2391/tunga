import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/budgets/budget_book.dart';
import 'package:tunga/budgets/budget_cycles.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/insights/money_figures.dart';
import 'package:tunga/insights/month_bounds.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  tearDown(() => monthStart = MonthStart.first);

  group('cycles', () {
    test('are named by the month Insights calls them', () {
      expect(BudgetCycles.of(DateTime(2026, 11, 14)), '2026-11');
      expect(BudgetCycles.of(DateTime(2026, 11, 30, 23, 59)), '2026-11');
      final november = BudgetCycles.bounds('2026-11');
      expect(november.from, DateTime(2026, 11));
      expect(november.until, DateTime(2026, 12));

      monthStart = MonthStart.payday;
      expect(BudgetCycles.of(DateTime(2026, 10, 25)), '2026-11');
      expect(BudgetCycles.of(DateTime(2026, 11, 24, 23)), '2026-11');
      expect(BudgetCycles.of(DateTime(2026, 11, 25)), '2026-12');
      final payday = BudgetCycles.bounds('2026-11');
      expect(payday.from, DateTime(2026, 10, 25));
      expect(payday.until, DateTime(2026, 11, 25));
    });

    test('roll over years and know February', () {
      expect(BudgetCycles.next('2026-12'), '2027-01');
      expect(BudgetCycles.shift('2027-01', -1), '2026-12');
      expect(BudgetCycles.bounds('2028-02').days, 29);
      expect(BudgetCycles.bounds('2027-02').days, 28);
      monthStart = MonthStart.payday;
      expect(BudgetCycles.bounds('2027-01').from, DateTime(2026, 12, 25));
      expect(BudgetCycles.between('2026-11', '2027-02'), [
        '2026-11',
        '2026-12',
        '2027-01',
      ]);
      expect(BudgetCycles.isValid('2026-13'), isFalse);
    });
  });

  group('budgets', () {
    late TestDatabase database;
    late Ledger ledger;
    late BudgetBook budgets;
    late String wallet;
    late String groceries;
    late String restaurants;
    late String utilities;
    late String internet;
    var now = DateTime(2026, 11, 14, 10);
    var keys = 0;

    setUp(() {
      now = DateTime(2026, 11, 14, 10);
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now);
      budgets = ledger.budgets;
      wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        openingBalanceMinor: 2000000,
        openedAt: DateTime(2026, 1, 1),
      );
      // Built in.
      groceries = 'category:food';
      restaurants = 'category:restaurants';
      utilities = 'category:utilities';
      internet = 'category:airtime';
    });

    tearDown(() => database.dispose());

    String pay(
      int amount, {
      String? categoryId,
      int fee = 0,
      DateTime? at,
      String? accountId,
    }) => ledger.recordManualPayment(
      accountId: accountId ?? wallet,
      amountMinor: amount,
      feeMinor: fee,
      categoryId: categoryId,
      counterpartyName: 'Test Shop',
      occurredAt: at ?? DateTime(2026, 11, 10, 12),
      idempotencyKey: 'pay:${keys++}',
    );

    String food({int amount = 200000, BudgetKind? kind}) => budgets.create(
      name: 'Food',
      currency: 'RWF',
      amountMinor: amount,
      categoryIds: [groceries, restaurants],
      kind: kind ?? BudgetKind.discretionary,
    );

    BudgetCycle cycle(String id, [String? at]) => budgets.cycleOf(id, at);

    group('making one', () {
      test('one category, or a group sharing one limit', () {
        final single = budgets.create(
          name: 'Utilities',
          currency: 'rwf',
          amountMinor: 50000,
          categoryIds: [utilities],
        );
        final group = food();

        final grouped = budgets.budget(group);
        expect(grouped.categoryIds, unorderedEquals([groceries, restaurants]));
        expect(grouped.kind, BudgetKind.discretionary);
        expect(grouped.fromCycle, '2026-11');
        expect(grouped.untilCycle, isNull);
        expect(budgets.budget(single).currency, 'RWF');
        expect(budgets.budgets().map((budget) => budget.name), [
          'Food',
          'Utilities',
        ]);
      });

      test('needs a name, a limit of zero or more, and a category', () {
        BudgetErrorCode? fails(void Function() action) {
          try {
            action();
          } on BudgetException catch (error) {
            return error.code;
          }
          return null;
        }

        void make({
          String name = 'Food',
          int amount = 1000,
          List<String>? categories,
          String? from,
        }) => budgets.create(
          name: name,
          currency: 'RWF',
          amountMinor: amount,
          categoryIds: categories ?? [groceries],
          fromCycle: from,
        );

        expect(fails(() => make(name: ' ')), BudgetErrorCode.invalidName);
        expect(fails(() => make(amount: -1)), BudgetErrorCode.invalidAmount);
        expect(fails(() => make(categories: [])), BudgetErrorCode.noCategories);
        expect(fails(() => make(from: '2026-10')), BudgetErrorCode.pastCycle);
        expect(budgets.budgets(includeStopped: true), isEmpty);
      });

      test('only active expense categories that are spending', () {
        final salary = ledger.createCategory(
          name: 'Test income',
          kind: LedgerAccountKind.income,
        );
        final old = ledger.createCategory(
          name: 'Old',
          kind: LedgerAccountKind.expense,
        );
        ledger.archiveCategory(old);
        for (final category in [
          salary,
          old,
          loanRepaymentCategoryId,
          loanLentCategoryId,
          'category:uncategorized_expense',
          'category:fees',
          'category:missing',
        ]) {
          expect(
            () => budgets.create(
              name: 'Test',
              currency: 'RWF',
              amountMinor: 1000,
              categoryIds: [category],
            ),
            throwsA(
              isA<BudgetException>().having(
                (error) => error.code,
                'code',
                BudgetErrorCode.categoryNotAllowed,
              ),
            ),
            reason: category,
          );
        }
      });

      test('a category is in one budget, whatever the currency', () {
        final first = food();

        expect(
          () => budgets.create(
            name: 'Groceries',
            currency: 'USD',
            amountMinor: 100,
            categoryIds: [groceries],
          ),
          throwsA(
            isA<BudgetException>()
                .having(
                  (error) => error.code,
                  'code',
                  BudgetErrorCode.categoryInAnotherBudget,
                )
                .having((error) => error.conflicts, 'conflicts', {
                  groceries: first,
                }),
          ),
        );
      });

      test('moving a category takes it from the other budget', () {
        final first = food();

        final second = budgets.create(
          name: 'Groceries',
          currency: 'RWF',
          amountMinor: 100000,
          categoryIds: [groceries],
          move: true,
        );

        expect(budgets.budget(first).categoryIds, [restaurants]);
        expect(budgets.budget(second).categoryIds, [groceries]);
      });

      test("moving can't leave the other budget empty", () {
        final first = budgets.create(
          name: 'Groceries',
          currency: 'RWF',
          amountMinor: 100000,
          categoryIds: [groceries],
        );

        expect(food, throwsA(isA<BudgetException>()));
        expect(
          () => budgets.create(
            name: 'Food',
            currency: 'RWF',
            amountMinor: 1,
            categoryIds: [groceries, restaurants],
            move: true,
          ),
          throwsA(
            isA<BudgetException>().having(
              (error) => error.code,
              'code',
              BudgetErrorCode.noCategories,
            ),
          ),
        );
        // Nothing changed.
        expect(budgets.budgets().single.id, first);
        expect(budgets.budget(first).categoryIds, [groceries]);
      });
    });

    group('spending', () {
      test("is Insights' Spent for its categories, fees included", () {
        final id = food();
        pay(30000, categoryId: groceries, fee: 250);
        pay(20000, categoryId: restaurants);
        pay(9000, categoryId: utilities);
        pay(4000);
        // Outside the cycle.
        pay(50000, categoryId: groceries, at: DateTime(2026, 10, 31, 23));
        pay(50000, categoryId: groceries, at: DateTime(2026, 12, 1));

        final spent = cycle(id);
        expect(spent.spentMinor, 50250);
        expect(spent.limitMinor, 200000);
        expect(spent.remainingMinor, 149750);
        expect(spent.overMinor, 0);
        expect(spent.usedFraction, closeTo(0.251, 0.001));
        expect(
          {
            for (final category in spent.categories)
              category.name: category.spentMinor,
          },
          {'Groceries': 30250, 'Fast food and restaurants': 20000},
        );
        expect(spent.transactionIds, hasLength(2));
      });

      test("transfers, loans and a transfer's fee aren't in a budget", () {
        final id = food();
        final bank = ledger.createAccount(
          name: 'Bank',
          type: TrackedAccountType.bank,
          openingBalanceMinor: 0,
          openedAt: DateTime(2026, 1, 1),
        );
        ledger.recordTransfer(
          fromAccountId: wallet,
          toAccountId: bank,
          amountMinor: 100000,
          feeMinor: 500,
          occurredAt: DateTime(2026, 11, 3),
          idempotencyKey: 'move:1',
        );
        pay(40000, categoryId: loanRepaymentCategoryId);

        expect(cycle(id).spentMinor, 0);
        final all = budgets.inCycle();
        expect(all.unbudgeted!.single.key, feeLinesKey);
        expect(all.unbudgeted!.single.spentMinor, 500);
      });

      test('a refund takes spending back in the cycle it happens', () {
        final id = food(amount: 10000);
        final paid = pay(30000, categoryId: groceries);
        ledger.refund(
          transactionId: paid,
          amountMinor: 5000,
          occurredAt: DateTime(2026, 11, 12),
          idempotencyKey: 'refund:1',
        );

        final spent = cycle(id);
        expect(spent.spentMinor, 25000);
        expect(spent.remainingMinor, 0);
        expect(spent.overMinor, 15000);
        expect(spent.usedFraction, 2.5);
      });

      test('more refunded than spent, or no limit, gives no fraction', () {
        final zero = budgets.create(
          name: 'Utilities',
          currency: 'RWF',
          amountMinor: 0,
          categoryIds: [utilities],
        );
        pay(1000, categoryId: utilities);
        expect(cycle(zero).usedFraction, isNull);
        expect(cycle(zero).overMinor, 1000);

        final id = food();
        final paid = pay(
          30000,
          categoryId: groceries,
          at: DateTime(2026, 10, 20),
        );
        ledger.refund(
          transactionId: paid,
          occurredAt: DateTime(2026, 11, 2),
          idempotencyKey: 'refund:2',
        );
        expect(cycle(id).spentMinor, -30000);
        expect(cycle(id).remainingMinor, 200000);
        expect(cycle(id).usedFraction, -0.15);
      });

      test('uncategorised and unbudgeted spending stay visible', () {
        food();
        pay(4000);
        pay(9000, categoryId: utilities);
        pay(1000, categoryId: internet);

        final all = budgets.inCycle();
        expect(all.uncategorizedMinor, 4000);
        expect(
          [for (final spend in all.unbudgeted!) (spend.name, spend.spentMinor)],
          [('Other utilities', 9000), ('Airtime and internet', 1000)],
        );
      });

      test(
        "budgets, uncategorised and unbudgeted add up to Insights' Spent",
        () {
          food();
          budgets.create(
            name: 'Utilities',
            currency: 'RWF',
            amountMinor: 50000,
            categoryIds: [utilities],
          );
          pay(30000, categoryId: groceries, fee: 250);
          pay(9000, categoryId: utilities, fee: 100);
          pay(1000, categoryId: internet);
          pay(4000, fee: 20);
          final refunded = pay(5000, categoryId: restaurants);
          ledger.refund(
            transactionId: refunded,
            amountMinor: 2000,
            occurredAt: DateTime(2026, 11, 11),
            idempotencyKey: 'refund:3',
          );

          final all = budgets.inCycle();
          final total =
              all.budgets.fold<int>(
                0,
                (sum, cycle) => sum + cycle.spentMinor!,
              ) +
              all.uncategorizedMinor! +
              all.unbudgeted!.fold<int>(
                0,
                (sum, spend) => sum + spend.spentMinor,
              );
          final bounds = BudgetCycles.bounds('2026-11');
          final insights = MoneyReport.of(
            MoneyFigures.of(
              ledger.activities(from: bounds.from, until: bounds.until),
              ledger.moneyLinks(),
            ),
            'RWF',
            ledger.rates,
          );
          expect(total, insights.spent.total!.minor);
        },
      );

      test('another currency is converted, or the budget is incomplete', () {
        final id = food();
        final dollars = ledger.createAccount(
          name: 'Card',
          type: TrackedAccountType.prepaidCard,
          currency: 'USD',
          openingBalanceMinor: 10000,
          openedAt: DateTime(2026, 1, 1),
        );
        pay(1000, categoryId: groceries);
        pay(500, categoryId: restaurants, accountId: dollars);

        final without = cycle(id);
        expect(without.spentMinor, isNull);
        expect(without.remainingMinor, isNull);
        expect(without.missingRates, {'USD'});
        expect(without.categories.first.spentMinor, isNull);

        ledger.rates.save(
          provider: 'Test',
          base: 'USD',
          rates: {'RWF': '1400'},
          effectiveAt: DateTime(2026, 11, 1),
        );
        // USD 5.00 at 1,400.
        expect(cycle(id).spentMinor, 1000 + 7000);
      });

      test('a month from the 25th counts from the 25th', () {
        monthStart = MonthStart.payday;
        final id = food();
        pay(1000, categoryId: groceries, at: DateTime(2026, 10, 26));
        pay(2000, categoryId: groceries, at: DateTime(2026, 11, 24, 20));
        pay(4000, categoryId: groceries, at: DateTime(2026, 11, 25, 1));

        expect(cycle(id).spentMinor, 3000);
      });
    });

    group('changing it', () {
      test('a new usual limit leaves earlier cycles as they were', () {
        final id = food();
        now = DateTime(2027, 1, 5);
        budgets.setAmount(id, 300000);

        expect(cycle(id, '2026-11').limitMinor, 200000);
        expect(cycle(id, '2026-12').limitMinor, 200000);
        expect(cycle(id, '2027-01').limitMinor, 300000);
        expect(cycle(id, '2027-02').limitMinor, 300000);
      });

      test("one cycle's limit is that cycle's only", () {
        final id = food();
        budgets.setCycleAmount(id, '2026-12', 350000);

        expect(cycle(id, '2026-11').hasOwnLimit, isFalse);
        expect(cycle(id, '2026-12').limitMinor, 350000);
        expect(cycle(id, '2026-12').hasOwnLimit, isTrue);
        expect(cycle(id, '2027-01').limitMinor, 200000);

        budgets.setCycleAmount(id, '2026-12', null);
        expect(cycle(id, '2026-12').limitMinor, 200000);
      });

      test('categories change from the current cycle on', () {
        final id = food();
        pay(20000, categoryId: restaurants);
        now = DateTime(2026, 12, 3);
        budgets.setCategories(id, [groceries, utilities]);
        pay(7000, categoryId: restaurants, at: DateTime(2026, 12, 4));
        pay(9000, categoryId: utilities, at: DateTime(2026, 12, 4));

        expect(
          budgets.budget(id, cycle: '2026-11').categoryIds,
          unorderedEquals([groceries, restaurants]),
        );
        expect(cycle(id, '2026-11').spentMinor, 20000);
        expect(cycle(id, '2026-12').spentMinor, 9000);
        // Restaurants is free from December, but not in November.
        budgets.create(
          name: 'Eating out',
          currency: 'RWF',
          amountMinor: 1,
          categoryIds: [restaurants],
        );
        expect(
          () => budgets.setCategories(id, []),
          throwsA(isA<BudgetException>()),
        );
      });

      test('a category moved out this cycle can come back', () {
        final id = food();
        now = DateTime(2026, 12, 3);
        budgets.setCategories(id, [groceries]);
        budgets.setCategories(id, [groceries, restaurants]);

        expect(
          budgets.budget(id).categoryIds,
          unorderedEquals([groceries, restaurants]),
        );
        expect(budgets.budget(id, cycle: '2026-11').categoryIds, hasLength(2));
      });

      test('essential or discretionary, and a new name', () {
        final id = food();
        budgets.setKind(id, BudgetKind.essential);
        budgets.rename(id, 'Food at home');

        expect(budgets.budget(id).kind, BudgetKind.essential);
        expect(budgets.budget(id).name, 'Food at home');
        expect(() => budgets.rename(id, ''), throwsA(isA<BudgetException>()));
      });
    });

    group('stopping and restoring', () {
      test('stopping keeps earlier cycles and frees its categories', () {
        final id = food();
        pay(20000, categoryId: groceries);
        now = DateTime(2027, 1, 5);
        budgets.stop(id);

        expect(budgets.budgets(), isEmpty);
        expect(cycle(id, '2026-12').spentMinor, 0);
        expect(cycle(id, '2026-11').spentMinor, 20000);
        expect(budgets.budget(id).untilCycle, '2027-01');
        budgets.create(
          name: 'Groceries',
          currency: 'RWF',
          amountMinor: 1,
          categoryIds: [groceries],
        );
      });

      test('one stopped in its first cycle is gone', () {
        final id = food();
        budgets.stop(id);

        expect(budgets.budgets(includeStopped: true), isEmpty);
        expect(() => budgets.budget(id), throwsA(isA<BudgetException>()));
      });

      test('restored in the cycle it stopped, it carries on', () {
        final id = food();
        now = DateTime(2026, 12, 2);
        budgets.stop(id);

        expect(budgets.restore(id), id);
        expect(budgets.budget(id).untilCycle, isNull);
        expect(budgets.budget(id).categoryIds, hasLength(2));
      });

      test('restored later, a new one starts and the gap stays', () {
        final id = food();
        now = DateTime(2026, 12, 2);
        budgets.stop(id);
        now = DateTime(2027, 2, 2);

        final again = budgets.restore(id);

        expect(again, isNot(id));
        expect(budgets.budget(again).fromCycle, '2027-02');
        expect(budgets.budget(again).categoryIds, hasLength(2));
        expect(budgets.budgets(cycle: '2027-01'), isEmpty);
      });

      test('a one-cycle budget can be made to repeat', () {
        final id = budgets.create(
          name: 'Party',
          currency: 'RWF',
          amountMinor: 50000,
          categoryIds: [restaurants],
          repeats: false,
        );
        expect(budgets.budget(id).isOneCycle, isTrue);
        expect(budgets.budgets(cycle: '2026-12'), isEmpty);

        budgets.restore(id);
        expect(budgets.budgets(cycle: '2026-12').single.id, id);
      });
    });

    group('planned payments', () {
      String plan(
        String title,
        int amount, {
        String? categoryId,
        String currency = 'RWF',
      }) => ledger.plans.add(
        title: title,
        amountMinor: amount,
        firstDueOn: DateTime(2026, 11, 25),
        categoryId: categoryId,
        currency: currency,
      );

      test('one is included in one budget, in its category and currency', () {
        final household = budgets.create(
          name: 'Household',
          currency: 'RWF',
          amountMinor: 200000,
          categoryIds: [utilities, internet],
        );
        final other = food();
        final power = plan('Electricity', 70000, categoryId: utilities);

        budgets.includePlan(household, power);
        expect(budgets.budget(household).planIds, [power]);
        expect(
          () => budgets.includePlan(other, power),
          throwsA(isA<BudgetException>()),
        );
        expect(
          () => budgets.includePlan(
            household,
            plan('Rent', 1, categoryId: groceries),
          ),
          throwsA(isA<BudgetException>()),
        );
        expect(
          () => budgets.includePlan(
            household,
            plan('Hosting', 1, categoryId: internet, currency: 'USD'),
          ),
          throwsA(isA<BudgetException>()),
        );
        budgets.excludePlan(power);
        expect(budgets.budget(household).planIds, isEmpty);
      });

      test('an essential budget protects its plans once', () {
        final housing = budgets.create(
          name: 'Housing',
          currency: 'RWF',
          amountMinor: 150000,
          categoryIds: [utilities],
          kind: BudgetKind.essential,
        );
        budgets.includePlan(
          housing,
          plan('Rent', 150000, categoryId: utilities),
        );

        expect(budgets.essentialProtection().single.extraMinor, 0);

        budgets.setAmount(housing, 180000);
        expect(budgets.essentialProtection().single.extraMinor, 30000);
      });

      test('a group offsets its plans once, for the whole budget', () {
        final household = budgets.create(
          name: 'Household',
          currency: 'RWF',
          amountMinor: 200000,
          categoryIds: [utilities, internet],
          kind: BudgetKind.essential,
        );
        budgets.includePlan(
          household,
          plan('Electricity', 70000, categoryId: utilities),
        );
        budgets.includePlan(
          household,
          plan('Internet', 40000, categoryId: internet),
        );
        pay(20000, categoryId: utilities);

        final protection = budgets.essentialProtection().single;
        expect(protection.remainingMinor, 180000);
        expect(protection.linkedOutstandingMinor, 110000);
        expect(protection.extraMinor, 70000);
      });

      test("a plan that no longer matches isn't offset", () {
        final household = budgets.create(
          name: 'Household',
          currency: 'RWF',
          amountMinor: 200000,
          categoryIds: [utilities, internet],
          kind: BudgetKind.essential,
        );
        final net = plan('Internet', 40000, categoryId: internet);
        budgets.includePlan(household, net);
        now = DateTime(2026, 12, 2);
        budgets.setCategories(household, [utilities]);

        final protection = budgets.essentialProtection().single;
        expect(protection.unresolved, [net]);
        expect(protection.extraMinor, 200000);
      });

      test('only the plan that no longer matches loses its offset', () {
        final household = budgets.create(
          name: 'Household',
          currency: 'RWF',
          amountMinor: 200000,
          categoryIds: [utilities, internet],
          kind: BudgetKind.essential,
        );
        budgets.includePlan(
          household,
          plan('Electricity', 70000, categoryId: utilities),
        );
        final net = plan('Internet', 40000, categoryId: internet);
        budgets.includePlan(household, net);
        now = DateTime(2026, 12, 2);
        budgets.setCategories(household, [utilities]);

        final protection = budgets.essentialProtection().single;
        expect(protection.unresolved, [net]);
        // November's electricity is overdue and still offset; the internet
        // plan isn't.
        expect(protection.linkedOutstandingMinor, 70000);
        expect(protection.extraMinor, 130000);
      });

      test('discretionary budgets protect nothing extra', () {
        food();
        expect(budgets.essentialProtection(), isEmpty);
      });
    });

    test('nothing a budget does touches the ledger', () {
      pay(30000, categoryId: groceries);
      final worth = ledger.netWorth();
      final entries = database.db
          .select('SELECT count(*) AS n FROM ledger_entries')
          .single['n'];

      final id = food();
      budgets.setAmount(id, 1);
      budgets.setCycleAmount(id, '2026-12', 5);
      budgets.setCategories(id, [groceries]);
      budgets.stop(id);

      expect(ledger.netWorth(), worth);
      expect(
        database.db
            .select('SELECT count(*) AS n FROM ledger_entries')
            .single['n'],
        entries,
      );
    });

    group('over its limit', () {
      test('is listed, and its reminder can be put away for the month', () {
        final id = food(amount: 10000);
        // A second budget, still within its limit.
        budgets.create(
          name: 'Utilities',
          currency: 'RWF',
          amountMinor: 50000,
          categoryIds: [utilities],
        );
        pay(12000, categoryId: groceries);

        expect(budgets.over().map((c) => c.budget.id), [id]);
        expect(budgets.overReminders().single.overMinor, 2000);

        budgets.dismissOverReminder(id);
        expect(budgets.overReminders(), isEmpty);
        // Still over: only the reminder is put away.
        expect(budgets.over().map((c) => c.budget.id), [id]);

        // The next month starts afresh.
        now = DateTime(2026, 12, 3, 10);
        pay(11000, categoryId: groceries, at: DateTime(2026, 12, 2));
        expect(budgets.overReminders().map((c) => c.budget.id), [id]);
      });

      test('a budget within its limit is not over', () {
        food(amount: 10000);
        pay(10000, categoryId: groceries);

        expect(budgets.over(), isEmpty);
        expect(budgets.overReminders(), isEmpty);
      });

      test("finds a category's budget", () {
        final id = food();

        expect(budgets.forCategory(restaurants)?.budget.id, id);
        expect(budgets.forCategory(utilities), isNull);
      });
    });
  });
}
