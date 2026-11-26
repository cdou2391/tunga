import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/goals/goal_book.dart';
import 'package:tunga/insights/money_figures.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/notifications/service_notices_screen.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late String wallet;
  // Midday in Rwanda on 14 Nov 2026.
  var now = DateTime.utc(2026, 11, 14, 10);

  // Made up, in M-Money's format.
  String received({
    String from = 'TEST PERSON',
    String id = '31600000201',
    int amount = 20000,
    String at = '2026-11-14 15:04:02',
  }) =>
      'You have received $amount RWF from $from (*********001) on your mobile '
      'money account at $at. Message from sender: . Your new '
      'balance:200000 RWF. Financial Transaction Id: $id.';

  setUp(() {
    now = DateTime.utc(2026, 11, 14, 10);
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
      openingBalanceMinor: 500000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  MoneyFigures figures() =>
      MoneyFigures.of(ledger.activities(), ledger.moneyLinks());

  String lend({
    int amount = 100000,
    String? from,
    int fee = 0,
    String? rate,
    String borrower = 'Test Person',
    String? beneficiaryId,
  }) => ledger.addLoan(
    name: 'Loan to $borrower',
    lender: borrower,
    currency: 'RWF',
    outstandingMinor: amount,
    direction: LoanDirection.lent,
    lentFromAccountId: from,
    feeMinor: fee,
    rate: rate,
    beneficiaryId: beneficiaryId,
  );

  group('lending', () {
    test('money already lent is owed to the person, in net worth', () {
      final activities = ledger.activities().length;
      final id = lend();

      final loan = ledger.loan(id);
      expect(loan.isLent, isTrue);
      expect(loan.outstandingMinor, 100000);
      expect(ledger.balanceOf(wallet), 500000);
      expect(ledger.netWorth()['RWF'], 600000);
      expect(ledger.loansOwedToYou(), {'RWF': 100000});
      expect(ledger.loansOwed(), isEmpty);
      // Its opening balance isn't something the person did.
      expect(ledger.activities(), hasLength(activities));
    });

    test('lent now moves it out of the account, counted as Lent', () {
      final id = lend(from: wallet, fee: 500);

      expect(ledger.balanceOf(wallet), 500000 - 100000 - 500);
      final loan = ledger.loan(id);
      expect(loan.outstandingMinor, 100000);
      expect(loan.originalMinor, 100000);
      // Only the fee is gone from net worth.
      expect(ledger.netWorth()['RWF'], 500000 - 500);

      final counted = figures();
      expect(counted.lent, {'RWF': 100000});
      expect(counted.spent, {'RWF': 500});
      expect(counted.borrowed, isEmpty);
      expect(counted.net, {'RWF': -100500});
    });

    test('a payment already recorded can become money lent', () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 50000,
        feeMinor: 100,
        counterpartyName: 'Test Person',
        idempotencyKey: 'pay',
      );
      expect(figures().spent, {'RWF': 50100});

      final id = ledger.addLoan(
        name: 'Loan to Test Person',
        lender: 'Test Person',
        currency: 'RWF',
        outstandingMinor: 0,
        direction: LoanDirection.lent,
        lentTransactionId: paid,
      );

      final loan = ledger.loan(id);
      expect(loan.outstandingMinor, 50000);
      expect(loan.originalMinor, 50000);
      expect(ledger.loanLentBy(paid), id);
      expect(ledger.activityItem(paid).categoryId, loanLentCategoryId);
      // The wallet moved once, when it was paid.
      expect(ledger.balanceOf(wallet), 500000 - 50100);
      final counted = figures();
      expect(counted.lent, {'RWF': 50000});
      expect(counted.spent, {'RWF': 100});
    });

    test('lending more on a loan raises what was lent', () {
      final id = ledger.addLoan(
        name: 'Loan',
        lender: 'Test Person',
        currency: 'RWF',
        outstandingMinor: 30000,
        originalMinor: 30000,
        direction: LoanDirection.lent,
      );
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 20000,
        idempotencyKey: 'more',
      );

      ledger.lendFromPayment(loanId: id, transactionId: paid);

      expect(ledger.loan(id).outstandingMinor, 50000);
      expect(ledger.loan(id).originalMinor, 50000);
      expect(
        () => ledger.lendFromPayment(loanId: id, transactionId: paid),
        throwsA(isA<LedgerException>()),
      );
    });

    test('money lent that is unlinked or reversed comes off the loan', () {
      final first = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 20000,
        idempotencyKey: 'a',
      );
      final second = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 30000,
        idempotencyKey: 'b',
      );
      final id = ledger.addLoan(
        name: 'Loan',
        lender: 'Test Person',
        currency: 'RWF',
        outstandingMinor: 0,
        direction: LoanDirection.lent,
        lentTransactionId: first,
      );
      ledger.lendFromPayment(loanId: id, transactionId: second);
      expect(ledger.loan(id).outstandingMinor, 50000);

      ledger.unlinkLending(second);
      expect(ledger.loan(id).outstandingMinor, 20000);
      expect(ledger.loanLentBy(second), isNull);

      ledger.reverse(transactionId: first, idempotencyKey: 'undo');
      expect(ledger.loan(id).outstandingMinor, 0);
    });

    test('a borrowed loan can\'t have money lent on it', () {
      final borrowed = ledger.addLoan(
        name: 'Bank loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 100000,
      );
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 1000,
        idempotencyKey: 'p',
      );
      expect(
        () => ledger.lendFromPayment(loanId: borrowed, transactionId: paid),
        throwsA(isA<LedgerException>()),
      );
    });
  });

  group('being repaid', () {
    test('without a rate, a repayment is all principal, Repaid to you', () {
      final id = lend(from: wallet);
      final worth = ledger.netWorth()['RWF'];

      final repaid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: wallet,
        amountMinor: 40000,
        idempotencyKey: 'repaid',
      );

      expect(ledger.balanceOf(wallet), 500000 - 100000 + 40000);
      expect(ledger.loan(id).outstandingMinor, 60000);
      // Money coming back from a loan is no richer or poorer.
      expect(ledger.netWorth()['RWF'], worth);
      final repayment = ledger.loanRepayments(id).single;
      expect(repayment.transactionId, repaid);
      expect(repayment.paidMinor, 40000);
      expect(repayment.principalMinor, 40000);
      expect(repayment.needsSplit, isFalse);
      final counted = figures();
      expect(counted.repaidToYou, {'RWF': 40000});
      expect(counted.received, isEmpty);
      expect(ledger.activityItem(repaid).categoryId, loanCollectedCategoryId);
    });

    test('beyond what\'s owed is interest, and nothing is owed after', () {
      final id = lend(amount: 10000);

      ledger.recordLoanRepayment(
        loanId: id,
        accountId: wallet,
        amountMinor: 12000,
        idempotencyKey: 'all',
      );

      expect(ledger.loan(id).outstandingMinor, 0);
      final repayment = ledger.loanRepayments(id).single;
      expect(repayment.principalMinor, 10000);
      expect(repayment.interestMinor, 2000);
    });

    test('what the person says is still owed sets the principal', () {
      final id = lend(rate: '12');

      final repaid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: wallet,
        amountMinor: 30000,
        balanceAfterMinor: 75000,
        idempotencyKey: 'split',
      );

      expect(ledger.loan(id).outstandingMinor, 75000);
      expect(ledger.loanRepayments(id).single.interestMinor, 5000);

      // Corrected later, the earlier split is replaced.
      ledger.splitLoanRepayment(transactionId: repaid, principalMinor: 30000);
      expect(ledger.loan(id).outstandingMinor, 70000);
    });

    test('unlinking a repayment puts it back on the loan', () {
      final id = lend();
      final repaid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: wallet,
        amountMinor: 25000,
        idempotencyKey: 'r',
      );

      ledger.unlinkLoanRepayment(repaid);

      expect(ledger.loan(id).outstandingMinor, 100000);
      expect(ledger.loanRepaidBy(repaid), isNull);
      expect(ledger.balanceOf(wallet), 525000);
    });

    test('a payment can\'t repay a loan to someone', () {
      final id = lend();
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 1000,
        idempotencyKey: 'p',
      );
      expect(
        () => ledger.linkLoanRepayment(loanId: id, transactionId: paid),
        throwsA(isA<LedgerException>()),
      );
    });

    test('installments are money expected in, settled by a repayment', () {
      final id = lend();
      final plan = ledger.plans.plan(
        ledger.setLoanInstallments(
          loanId: id,
          amountMinor: 25000,
          firstDueOn: DateTime.utc(2026, 11, 20),
          sourceAccountId: wallet,
        ),
      );

      expect(plan.isIncome, isTrue);
      expect(plan.categoryId, loanCollectedCategoryId);
      expect(plan.kind, PlanKind.loanInstallment);

      final repaid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: wallet,
        amountMinor: 25000,
        idempotencyKey: 'installment',
      );
      ledger.plans.settleWith(
        planId: plan.id,
        dueOn: DateTime.utc(2026, 11, 20),
        transactionId: repaid,
        amountMinor: 25000,
      );
      expect(
        ledger.plans.occurrence(plan.id, DateTime.utc(2026, 11, 20)).status,
        OccurrenceStatus.paid,
      );
    });
  });

  group('repayments in texts', () {
    test('money from the borrower is offered, never linked by itself', () {
      final id = lend();
      now = now.add(const Duration(hours: 6));

      payments.receiveMessage(received());
      payments.receiveMessage(
        received(from: 'SOMEONE ELSE', id: '31600000202'),
      );

      final offer = ledger.loanCollectionOffers().single;
      expect(offer.loanId, id);
      expect(offer.amountMinor, 20000);
      expect(offer.borrower, 'Test Person');
      expect(ledger.loan(id).outstandingMinor, 100000);

      ledger.linkLoanRepayment(loanId: id, transactionId: offer.transactionId);
      expect(ledger.loan(id).outstandingMinor, 80000);
      expect(ledger.loanCollectionOffers(), isEmpty);
      expect(figures().repaidToYou, {'RWF': 20000});
    });

    test('turned down, it isn\'t offered for that loan again', () {
      lend();
      now = now.add(const Duration(hours: 6));
      payments.receiveMessage(received());
      final offer = ledger.loanCollectionOffers().single;

      ledger.dismissLoanCollection(offer.transactionId, offer.loanId);

      expect(ledger.loanCollectionOffers(), isEmpty);
    });

    test('money received before the loan was added isn\'t offered', () {
      payments.receiveMessage(received(at: '2026-11-13 09:00:00'));
      lend();

      expect(ledger.loanCollectionOffers(), isEmpty);
    });

    test('a saved beneficiary\'s money is offered whatever the name', () {
      final beneficiary = ledger.beneficiaries.add(
        name: 'Cousin',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
      final id = lend(borrower: 'Cousin', beneficiaryId: beneficiary);
      now = now.add(const Duration(hours: 6));
      payments.receiveMessage(received());
      final transaction = ledger.activities().first.id;
      database.db.execute(
        'UPDATE transactions SET beneficiary_id = ? WHERE id = ?',
        [beneficiary, transaction],
      );

      expect(ledger.loanCollectionOffers().single.loanId, id);
    });

    Future<void> pumpNotifications(WidgetTester tester) async {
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

    testWidgets('To confirm offers it, and confirming counts it', (
      tester,
    ) async {
      final id = lend();
      now = now.add(const Duration(hours: 6));
      payments.receiveMessage(received());
      await pumpNotifications(tester);

      expect(
        find.text('Test Person repaying Loan to Test Person?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Count it'));
      await tester.pumpAndSettle();

      expect(ledger.loan(id).outstandingMinor, 80000);
      expect(
        find.text('Test Person repaying Loan to Test Person?'),
        findsNothing,
      );
    });

    test('a borrowed loan\'s lender texts aren\'t offered', () {
      ledger.addLoan(
        name: 'Test Person',
        lender: 'Test Person',
        currency: 'RWF',
        outstandingMinor: 100000,
      );
      now = now.add(const Duration(hours: 6));
      payments.receiveMessage(received());

      expect(ledger.loanCollectionOffers(), isEmpty);
    });
  });

  test('debt goals and Progress leave out what the person is owed', () {
    lend();
    final borrowed = ledger.addLoan(
      name: 'Bank loan',
      lender: 'Test Bank',
      currency: 'RWF',
      outstandingMinor: 100000,
    );

    expect(ledger.goals.loansToRepay().map((loan) => loan.id), [borrowed]);
    expect(
      ledger.loans(direction: LoanDirection.borrowed).map((loan) => loan.id),
      [borrowed],
    );
    expect(ledger.loans(), hasLength(2));
  });
}
