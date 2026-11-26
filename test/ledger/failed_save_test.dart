import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

/// A save that fails partway, as a full disk would make it, leaves nothing of
/// itself behind.
void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String bank;
  late String loan;
  final now = DateTime.utc(2026, 11, 14, 10);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    bank = ledger.createAccount(
      name: 'BK',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 2000000,
      openedAt: DateTime.utc(2025, 1, 1),
    );
    loan = ledger.addLoan(
      name: 'Staff loan',
      lender: 'Test Bank',
      currency: 'RWF',
      outstandingMinor: 1000000,
      originalMinor: 1000000,
      installmentMinor: 100000,
    );
    ledger.setLoanInstallments(
      loanId: loan,
      amountMinor: 100000,
      firstDueOn: calendarDay(2026, 11, 25),
    );
  });

  tearDown(() => database.dispose());

  /// Makes every write to [table] fail.
  void failWritesTo(String table) => database.db.execute(
    'CREATE TEMP TRIGGER fail_$table BEFORE INSERT ON $table '
    "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
  );

  Map<String, int> counts() => {
    for (final table in [
      'transactions',
      'ledger_entries',
      'loan_repayments',
      'planned_occurrences',
      'planned_settlements',
    ])
      table:
          database.db.select('SELECT count(*) AS n FROM $table').first['n']
              as int,
  };

  String planId() => ledger.plans.plans().single.id;

  test('a repayment that can\'t be put on its loan saves no payment', () {
    final before = counts();
    failWritesTo('loan_repayments');

    expect(
      () => ledger.recordLoanRepayment(
        loanId: loan,
        accountId: bank,
        amountMinor: 100000,
        idempotencyKey: 'repay:1',
      ),
      throwsA(isA<SqliteException>()),
    );

    expect(counts(), before);
    expect(ledger.balanceOf(bank), 2000000);
    expect(ledger.loan(loan).outstandingMinor, 1000000);
    expect(ledger.integrityProblems(), isEmpty);
  });

  test('a settlement that fails partway leaves none of it', () {
    final paid = ledger.recordManualPayment(
      accountId: bank,
      amountMinor: 100000,
      idempotencyKey: 'pay:1',
    );
    final before = counts();
    failWritesTo('planned_settlements');

    expect(
      () => ledger.plans.settle(
        planId: planId(),
        dueOn: calendarDay(2026, 11, 25),
        transactionId: paid,
        amountMinor: 100000,
      ),
      throwsA(isA<SqliteException>()),
    );

    expect(counts(), before);
    final due = ledger.plans.occurrence(planId(), calendarDay(2026, 11, 25));
    expect(due.status.isOpen, isTrue);
    expect(due.remainingMinor, 100000);
  });

  test('a part that fails inside a larger save is undone, the rest kept', () {
    // As a payment from a plan posts: if settling it fails, the payment
    // still stands, without half a settlement.
    failWritesTo('loan_repayments');
    final before = counts();

    final paid = ledger.atomically(() {
      final paid = ledger.recordManualPayment(
        accountId: bank,
        amountMinor: 100000,
        idempotencyKey: 'pay:1',
      );
      expect(
        () => ledger.atomically(() {
          ledger.plans.settle(
            planId: planId(),
            dueOn: calendarDay(2026, 11, 25),
            transactionId: paid,
            amountMinor: 100000,
          );
          ledger.repayLoanOfPlan(planId(), paid);
        }),
        throwsA(isA<SqliteException>()),
      );
      return paid;
    });

    expect(ledger.transaction(paid), isNotNull);
    expect(counts()['transactions'], before['transactions']! + 1);
    expect(counts()['planned_settlements'], before['planned_settlements']);
    expect(counts()['planned_occurrences'], before['planned_occurrences']);
    expect(ledger.loan(loan).outstandingMinor, 1000000);
    expect(ledger.integrityProblems(), isEmpty);
  });

  testWidgets('a repayment whose installment can\'t be settled saves neither', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: LoanDetailScreen(ledger: ledger, loanId: loan, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    final before = counts();
    failWritesTo('planned_settlements');

    await tester.tap(find.text('Record repayment'));
    await tester.pumpAndSettle();
    final save = find.text('Save repayment');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isA<SqliteException>());
    expect(counts(), before);
    expect(ledger.balanceOf(bank), 2000000);
    expect(ledger.loanRepayments(loan), isEmpty);
  });
}
