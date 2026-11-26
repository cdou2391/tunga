import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/insights/to_spend.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

/// A year of heavy use: about 30 payments a day across ten categories, and
/// eight budgets. Budgets are read on every visit to the screens, so they
/// have to stay quick on a long history.
void main() {
  test('a year of heavy use reads quickly', () {
    final database = TestDatabase();
    addTearDown(database.dispose);
    final now = DateTime(2026, 11, 28, 12);
    final ledger = Ledger(database.db, now: () => now);
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 900000000,
      openedAt: DateTime(2025, 11, 1),
    );
    const categories = [
      'category:food',
      'category:restaurants',
      'category:transport',
      'category:utilities',
      'category:airtime',
      'category:health',
      'category:shopping',
      'category:entertainment',
      'category:family',
      'category:education',
    ];
    final filled = Stopwatch()..start();
    var count = 0;
    ledger.atomically(() {
      for (var day = 0; day < 365; day++) {
        final date = DateTime(2025, 11, 29).add(Duration(days: day));
        for (var i = 0; i < 30; i++) {
          ledger.recordManualPayment(
            accountId: wallet,
            amountMinor: 500 + (i * 37 + day) % 9000,
            feeMinor: i.isEven ? 100 : 0,
            categoryId: i % 11 == 10 ? null : categories[i % 10],
            counterpartyName: 'Test Shop $i',
            occurredAt: date.add(Duration(minutes: 20 * i)),
            idempotencyKey: 'pay:$day:$i',
          );
          count++;
        }
      }
    });
    filled.stop();
    for (var b = 0; b < 8; b++) {
      ledger.budgets.create(
        name: 'Budget $b',
        currency: 'RWF',
        amountMinor: 1000000,
        categoryIds: [categories[b]],
        kind: b.isEven ? BudgetKind.essential : BudgetKind.discretionary,
      );
    }

    final list = Stopwatch()..start();
    final cycle = ledger.budgets.inCycle();
    list.stop();
    final detail = Stopwatch()..start();
    ledger.budgets.cycleOf(cycle.budgets.first.budget.id);
    detail.stop();
    final protection = Stopwatch()..start();
    ledger.budgets.essentialProtection();
    protection.stop();

    final toSpend = Stopwatch()..start();
    loadToSpend(ledger, now);
    toSpend.stop();

    // ignore: avoid_print
    print(
      '$count payments (filled in ${filled.elapsedMilliseconds} ms): '
      'list ${list.elapsedMilliseconds} ms, '
      'one budget ${detail.elapsedMilliseconds} ms, '
      'protection ${protection.elapsedMilliseconds} ms, '
      'To spend ${toSpend.elapsedMilliseconds} ms',
    );
    expect(cycle.budgets, hasLength(8));
    expect(cycle.budgets.every((budget) => budget.spentMinor! > 0), isTrue);
    // Generous, so a slow machine doesn't fail it; the print shows the truth.
    expect(list.elapsed, lessThan(const Duration(seconds: 2)));
    expect(detail.elapsed, lessThan(const Duration(seconds: 2)));
    expect(toSpend.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
