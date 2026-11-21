import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/insights/insights_tabs.dart';
import 'package:ranga/insights/progress.dart';
import 'package:ranga/ledger/currency.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/planned/due_dates.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String bank;
  final now = DateTime(2026, 11, 19, 12);
  final firstDue = calendarDay(2026, 11, 15);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 5, 1),
    );
  });
  tearDown(() => database.dispose());

  Progress progress() => loadProgress(
    ledger: ledger,
    now: now,
    currency: 'RWF',
    firstTransactionAt: ledger.firstTransactionAt(),
  );

  Future<void> showProgress(
    WidgetTester tester, {
    bool hidden = false,
    bool compact = false,
  }) async {
    tester.view.physicalSize = compact
        ? const Size(320, 640)
        : const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: compact
            ? (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              )
            : null,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: ProgressView(
                progress: progress(),
                isHidden: hidden,
                onPlan: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final scenario in [
    'unknown interest',
    'zero interest',
    'interest-bearing',
    'partly paid installment',
    'future pause',
    'ended schedule',
    'changed future amount',
    'skipped installment',
    'no installments',
  ]) {
    testWidgets('$scenario shows recorded progress without a payoff promise', (
      tester,
    ) async {
      final id = ledger.addLoan(
        name: 'Test loan',
        lender: 'Test lender',
        currency: 'RWF',
        outstandingMinor: 300000,
        originalMinor: 400000,
        installmentMinor: 100000,
        rate: switch (scenario) {
          'zero interest' => '0',
          'interest-bearing' => '24',
          _ => null,
        },
      );
      if (scenario != 'no installments') {
        final plan = ledger.setLoanInstallments(
          loanId: id,
          amountMinor: 100000,
          firstDueOn: firstDue,
          endsOn: scenario == 'ended schedule'
              ? calendarDay(2026, 12, 15)
              : null,
        );
        switch (scenario) {
          case 'partly paid installment':
            final transaction = ledger.recordLoanRepayment(
              loanId: id,
              accountId: bank,
              amountMinor: 50000,
              principalMinor: 40000,
              idempotencyKey: 'partial-repayment',
              occurredAt: DateTime(2026, 11, 16),
            );
            ledger.plans.settle(
              planId: plan,
              dueOn: firstDue,
              transactionId: transaction,
              amountMinor: 50000,
            );
            expect(
              ledger.plans.occurrence(plan, firstDue).remainingMinor,
              50000,
            );
            expect(ledger.loanRepayments(id).single.interestMinor, 10000);
          case 'future pause':
            ledger.plans.pause(plan, from: calendarDay(2026, 12, 1));
          case 'changed future amount':
            ledger.setLoanInstallments(
              loanId: id,
              amountMinor: 50000,
              firstDueOn: calendarDay(2026, 12, 15),
            );
          case 'skipped installment':
            ledger.plans.skip(plan, calendarDay(2026, 12, 15));
        }
      }

      // An installment is a payment, not necessarily principal. A partial
      // payment of 50,000 above reduced principal by only 40,000.
      final partlyPaid = scenario == 'partly paid installment';
      final left = partlyPaid ? 260000 : 300000;
      final loan = progress().loans.single;
      expect(loan.left, Money(left, 'RWF'));
      expect(loan.repaidShare, partlyPaid ? 0.35 : 0.25);

      await showProgress(tester);
      expect(find.text('Test loan'), findsOneWidget);
      expect(find.text(formatMoney(left, 'RWF')), findsOneWidget);
      expect(
        find.textContaining(partlyPaid ? '35% repaid' : '25% repaid'),
        findsOneWidget,
      );
      expect(find.textContaining('Paid off by'), findsNothing);
      expect(find.textContaining('at this pace'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final hidden in [false, true]) {
    testWidgets('unknown original fits large text, hidden=$hidden', (
      tester,
    ) async {
      ledger.addLoan(
        name: 'Loan without original amount',
        lender: 'Test lender',
        currency: 'RWF',
        outstandingMinor: 300000,
      );
      expect(progress().loans.single.repaidShare, isNull);

      await showProgress(tester, hidden: hidden, compact: true);
      await tester.ensureVisible(find.text('Loan without original amount'));
      await tester.pumpAndSettle();
      expect(find.text('Loan without original amount'), findsOneWidget);
      expect(find.textContaining('% repaid'), findsNothing);
      expect(find.textContaining('Paid off by'), findsNothing);
      expect(tester.takeException(), isNull);
      if (hidden) {
        expect(find.textContaining(RegExp(r'\d{1,3},\d{3}')), findsNothing);
      } else {
        expect(find.text('RWF 300,000'), findsOneWidget);
      }
    });
  }
}
