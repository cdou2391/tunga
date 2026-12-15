import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
import 'package:tunga/notifications/service_notices_screen.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late String wallet;
  // Midday in Rwanda on 14 Nov 2026.
  final now = DateTime.utc(2026, 11, 14, 10);

  // Made up, in M-Money's format.
  String payout({
    String from = 'Test Loan',
    String id = '31600000101',
    int amount = 100000,
  }) =>
      'You have received $amount RWF from $from (*********001) on your mobile '
      'money account at 2026-11-14 15:04:02. Message from sender: . Your new '
      'balance:200000 RWF. Financial Transaction Id: $id.';

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      const RailRegistry([]),
      now: () => now,
    );
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  group('a payout from a lender', () {
    test('is offered as a loan, until it is one or turned down', () {
      payments.receiveMessage(payout());
      payments.receiveMessage(payout(from: 'TEST PERSON', id: '31600000102'));

      final offered = ledger.loanPayouts().single;
      expect(offered.lender, 'Test Loan');
      expect(offered.amountMinor, 100000);
      expect(offered.accountId, wallet);

      ledger.dismissLoanPayout(offered.transactionId);
      expect(ledger.loanPayouts(), isEmpty);
    });

    test('becomes a loan without moving the wallet twice', () {
      payments.receiveMessage(payout());
      final offered = ledger.loanPayouts().single;
      final worth = ledger.netWorth()['RWF']!;

      final id = ledger.addLoan(
        name: 'Test Loan',
        lender: 'Test Loan',
        currency: 'RWF',
        outstandingMinor: offered.amountMinor,
        rate: '12',
        repaidFromProvider: 'MTN MoMo',
        payoutTransactionId: offered.transactionId,
      );

      final loan = ledger.loan(id);
      expect(loan.outstandingMinor, 100000);
      expect(loan.originalMinor, 100000);
      // Interest counts from the day it arrived, in Rwanda.
      expect(loan.interestFrom, DateTime.utc(2026, 11, 14));
      expect(ledger.balanceOf(wallet), 200000);
      // Borrowing doesn't make anyone richer.
      expect(ledger.netWorth()['RWF'], worth - 100000);
      expect(
        ledger.activityItem(offered.transactionId).categoryId,
        loanReceivedCategoryId,
      );
      expect(ledger.loanReceivedBy(offered.transactionId), id);
      expect(ledger.loanPayouts(), isEmpty);
      // Still one row in Activities.
      expect(
        ledger.activities().where(
          (item) =>
              item.description != null &&
              item.description!.startsWith('Borrowed'),
        ),
        isEmpty,
      );
      expect(
        () => ledger.addLoan(
          name: 'Again',
          lender: 'Test Loan',
          currency: 'RWF',
          outstandingMinor: 100000,
          payoutTransactionId: offered.transactionId,
        ),
        throwsA(isA<LedgerException>()),
      );
    });

    test('each payout is its own loan', () {
      payments.receiveMessage(payout());
      payments.receiveMessage(payout(id: '31600000103', amount: 50000));

      for (final offered in ledger.loanPayouts()) {
        ledger.addLoan(
          name: 'Test Loan',
          lender: 'Test Loan',
          currency: 'RWF',
          outstandingMinor: offered.amountMinor,
          payoutTransactionId: offered.transactionId,
        );
      }

      expect(
        ledger.loans().map((loan) => loan.outstandingMinor).toList()..sort(),
        [50000, 100000],
      );
    });

    test('reversing it takes the loan back off', () {
      payments.receiveMessage(payout());
      final offered = ledger.loanPayouts().single;
      final id = ledger.addLoan(
        name: 'Test Loan',
        lender: 'Test Loan',
        currency: 'RWF',
        outstandingMinor: offered.amountMinor,
        payoutTransactionId: offered.transactionId,
      );

      ledger.reverse(
        transactionId: offered.transactionId,
        idempotencyKey: 'undo:1',
      );

      expect(ledger.loan(id).outstandingMinor, 0);
      expect(ledger.balanceOf(wallet), 100000);
    });
  });

  group('To confirm', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: ServiceNoticesScreen(
            notices: ledger.serviceNotices,
            ledger: ledger,
            payments: payments,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Add loan fills in what the text said', (tester) async {
      payments.receiveMessage(payout());
      await pump(tester);

      expect(find.text('Loan from Test Loan?'), findsOneWidget);
      await tester.tap(find.text('Add loan'));
      await tester.pumpAndSettle();

      expect(find.byType(LoanFormScreen), findsOneWidget);
      expect(
        find.text('Received RWF 100,000 into MoMo on 14 Nov'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Rate (optional)'),
        '12',
      );
      await tester.ensureVisible(find.text('Add loan'));
      await tester.tap(find.text('Add loan'));
      await tester.pumpAndSettle();

      final loan = ledger.loans().single;
      expect(loan.lender, 'Test Loan');
      expect(loan.rate, '12');
      expect(loan.repaidFromProvider, 'MTN MoMo');
      expect(find.text('Loan from Test Loan?'), findsNothing);
    });

    testWidgets('Not a loan leaves it as money received', (tester) async {
      payments.receiveMessage(payout());
      await pump(tester);

      await tester.tap(find.text('Not a loan'));
      await tester.pumpAndSettle();

      expect(find.text('Loan from Test Loan?'), findsNothing);
      expect(ledger.loanPayouts(), isEmpty);
      expect(ledger.loans(), isEmpty);
    });
  });

  testWidgets('with no loans yet, a payout is offered on Loans', (
    tester,
  ) async {
    payments.receiveMessage(payout());
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: LoansScreen(ledger: ledger, now: () => now),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Know what you owe'), findsOneWidget);
    expect(find.text('From Test Loan'), findsOneWidget);
    expect(find.text('RWF 100,000 on 14 Nov 2026'), findsOneWidget);

    await tester.tap(find.text('Add this loan'));
    await tester.pumpAndSettle();
    expect(find.byType(LoanFormScreen), findsOneWidget);
  });
}
