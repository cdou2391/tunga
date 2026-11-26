import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late String bank;
  late String wallet;
  // Midday in Rwanda on 14 Nov 2026.
  final now = DateTime.utc(2026, 11, 14, 10);

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer())]),
      now: () => now,
    );
    bank = ledger.createAccount(
      name: 'BK',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 2000000,
      openedAt: DateTime.utc(2025, 1, 1),
    );
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
      openedAt: DateTime.utc(2025, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  // Made up, with the amounts of a real staff loan.
  String staffLoan() {
    final id = ledger.addLoan(
      name: 'Staff loan',
      lender: 'Test Bank',
      currency: 'RWF',
      outstandingMinor: 28859157,
      installmentMinor: 569669,
    );
    ledger.setLoanInstallments(
      loanId: id,
      amountMinor: 569669,
      firstDueOn: day(2026, 11, 25),
      endsOn: day(2030, 9, 25),
    );
    return id;
  }

  String moMoLoan({String lender = 'Test Loan'}) => ledger.addLoan(
    name: 'MoMo loan',
    lender: lender,
    currency: 'RWF',
    outstandingMinor: 60000,
    repaidFromProvider: 'MTN MoMo',
  );

  group('installments', () {
    test('are a planned payment of the loan\'s, in Loan repayment', () {
      final id = staffLoan();

      final plan = ledger.loanPlan(id)!;
      expect(plan.kind, PlanKind.loanInstallment);
      expect(plan.loanId, id);
      expect(plan.categoryId, 'category:loan_repayment');
      expect(
        ledger.plans
            .occurrences(from: day(2026, 11, 1), to: day(2027, 1, 31))
            .map((o) => o.dueOn),
        [day(2026, 11, 25), day(2026, 12, 25), day(2027, 1, 25)],
      );
      // Once in Planned payments.
      expect(ledger.plans.plans(), hasLength(1));
    });

    test('a loan repaid in full has no installment still due', () {
      // Made up: a short loan repaid early, not against an installment.
      final id = ledger.addLoan(
        name: 'Phone loan',
        lender: 'Test Lender',
        currency: 'RWF',
        outstandingMinor: 100000,
        installmentMinor: 50000,
      );
      ledger.setLoanInstallments(
        loanId: id,
        amountMinor: 50000,
        firstDueOn: day(2026, 11, 18),
        endsOn: day(2026, 12, 18),
      );
      expect(ledger.plans.next()?.dueOn, day(2026, 11, 18));

      final repaid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: bank,
        amountMinor: 100000,
        principalMinor: 100000,
        idempotencyKey: 'repay:all',
        occurredAt: DateTime.utc(2026, 11, 14, 9),
      );
      expect(ledger.loan(id).outstandingMinor, 0);

      expect(ledger.plans.next(), isNull);
      expect(ledger.plans.upcoming(), isEmpty);
      expect(ledger.plans.openUpTo(day(2026, 12, 31)), isEmpty);

      // Reversed, the loan is owed again, and so are its installments.
      ledger.reverse(transactionId: repaid, idempotencyKey: 'undo:repay');
      expect(ledger.loan(id).outstandingMinor, 100000);
      expect(ledger.plans.next()?.dueOn, day(2026, 11, 18));
    });

    test('closing the loan puts them away, reopening brings them back', () {
      final id = staffLoan();

      ledger.closeLoan(id);
      expect(ledger.plans.plans(), isEmpty);
      ledger.reopenLoan(id);
      expect(ledger.plans.plans(), hasLength(1));
    });

    test('a payment started from one repays the loan', () async {
      final id = staffLoan();
      final plan = ledger.loanPlan(id)!;
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: '250788123456',
          amountMinor: 50000,
          categoryId: 'category:loan_repayment',
          plannedPlanId: plan.id,
          plannedDueOn: day(2026, 11, 25),
        ),
        clientKey: 'pay',
      );
      await payments.send(intent.id);
      payments.returnedFromRail(intent.id);
      payments.reportCompleted(intent.id);

      final repayment = ledger.loanRepayments(id).single;
      expect(repayment.needsSplit, isTrue);
      expect(
        ledger.plans.occurrence(plan.id, day(2026, 11, 25)).status,
        OccurrenceStatus.partlyPaid,
      );
    });
  });

  group('MoMo loan texts', () {
    // Made up, in M-Money's formats.
    String unnamed({String id = '31600000001'}) =>
        '7250 RWF has been used to pay your loan at 2026-11-14 18:50:51. Your '
        'new balance: 32750 RWF. Financial Transaction Id: $id.';

    String named(String lender, {String id = '31600000002'}) =>
        'Your repayment of 5000 RWF for loan id 123 to $lender has been '
        'successfully completed 2026-11-14 12:32:13. Financial transaction '
        'id: $id.';

    test('repay the one MoMo loan tunga tracks', () {
      final id = moMoLoan();

      payments.receiveMessage(unnamed());

      final repayment = ledger.loanRepayments(id).single;
      expect(repayment.paidMinor, 7250);
      expect(repayment.needsSplit, isTrue);
      expect(
        ledger.activityItem(repayment.transactionId).categoryId,
        'category:loan_repayment',
      );
    });

    test('with two, the lender the text names', () {
      moMoLoan(lender: 'Other Loan');
      final id = moMoLoan(lender: 'Test Loan');

      payments.receiveMessage(named('Test Loan'));
      payments.receiveMessage(unnamed());

      expect(ledger.loanRepayments(id), hasLength(1));
      // The unnamed one can't tell which, so it stays spending.
      expect(
        ledger.loans().expand((loan) => ledger.loanRepayments(loan.id)),
        hasLength(1),
      );
    });

    test('without a MoMo loan, they stay as today', () {
      staffLoan();

      payments.receiveMessage(unnamed());

      expect(
        ledger.loans().expand((l) => ledger.loanRepayments(l.id)),
        isEmpty,
      );
    });

    test('a repaid text is suggested for the loan\'s next installment', () {
      final id = moMoLoan();
      ledger.setLoanInstallments(
        loanId: id,
        amountMinor: 10000,
        firstDueOn: day(2026, 11, 10),
      );

      payments.receiveMessage(unnamed());

      final suggestion = ledger.plans.suggestions().single;
      expect(suggestion.planId, ledger.loanPlan(id)!.id);
      expect(suggestion.dueOn, day(2026, 11, 10));
    });

    test('the same text twice repays once', () {
      final id = moMoLoan();

      payments.receiveMessage(unnamed());
      payments.receiveMessage(unnamed());

      expect(ledger.loanRepayments(id), hasLength(1));
    });
  });

  group('the repayment form', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildTungaTheme(), home: screen),
      );
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextFormField),
    );

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('paying an installment settles it and lowers the loan', (
      tester,
    ) async {
      final id = staffLoan();
      await pump(
        tester,
        LoanDetailScreen(ledger: ledger, loanId: id, now: () => now),
      );
      expect(find.text('NEXT PAYMENT'), findsOneWidget);
      expect(find.text('25 Nov'), findsOneWidget);
      expect(find.text('In 11 days'), findsOneWidget);
      // Without a way to pay through tunga, installments are recorded.
      expect(find.text('Pay'), findsNothing);
      expect(find.text('Record'), findsWidgets);

      await tap(tester, find.text('Record repayment'));
      expect(find.text('Pay installment'), findsOneWidget);
      await tester.enterText(field('Balance after (optional)'), '28431807');
      await tap(tester, find.text('Save repayment'));

      final plan = ledger.loanPlan(id)!;
      expect(
        ledger.plans.occurrence(plan.id, day(2026, 11, 25)).status,
        OccurrenceStatus.paid,
      );
      expect(ledger.loan(id).outstandingMinor, 28431807);
      expect(find.text('25 Nov'), findsNothing);
      expect(find.text('25 Dec'), findsOneWidget);
      expect(find.text('In 41 days'), findsOneWidget);
    });

    testWidgets('with a way to pay, Pay opens Send money for the installment', (
      tester,
    ) async {
      final id = staffLoan();
      await pump(
        tester,
        LoanDetailScreen(
          ledger: ledger,
          loanId: id,
          payments: payments,
          now: () => now,
        ),
      );

      expect(find.text('Record'), findsNothing);
      // The next one's, and one for each later installment shown.
      expect(find.text('Pay'), findsNWidgets(3));
      await tap(tester, find.text('Pay').first);
      expect(find.byType(SendMoneyScreen), findsOneWidget);
    });

    testWidgets('one not paid on time is late', (tester) async {
      final id = ledger.addLoan(
        name: 'Staff loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 1000000,
      );
      ledger.setLoanInstallments(
        loanId: id,
        amountMinor: 100000,
        firstDueOn: day(2026, 11, 10),
      );
      await pump(
        tester,
        LoanDetailScreen(ledger: ledger, loanId: id, now: () => now),
      );

      expect(find.text('10 Nov'), findsOneWidget);
      expect(find.text('4 days late'), findsOneWidget);
    });

    testWidgets('an extra repayment can go all off the principal', (
      tester,
    ) async {
      final id = staffLoan();
      await pump(
        tester,
        RepaymentFormScreen(
          ledger: ledger,
          loan: ledger.loan(id),
          now: () => now,
        ),
      );

      await tester.enterText(field('Amount paid'), '1000000');
      await tap(tester, find.text('Extra, all off the principal'));
      expect(field('Balance after (optional)'), findsNothing);
      await tap(tester, find.text('Save repayment'));

      expect(ledger.loan(id).outstandingMinor, 28859157 - 1000000);
      final plan = ledger.loanPlan(id)!;
      expect(
        ledger.plans.occurrence(plan.id, day(2026, 11, 25)).status,
        OccurrenceStatus.upcoming,
      );
    });

    testWidgets('or count as the next installment', (tester) async {
      final id = staffLoan();
      await pump(
        tester,
        RepaymentFormScreen(
          ledger: ledger,
          loan: ledger.loan(id),
          now: () => now,
        ),
      );

      expect(find.text('The installment due 25 Nov 2026'), findsOneWidget);
      await tap(tester, find.text('Save repayment'));

      final plan = ledger.loanPlan(id)!;
      expect(
        ledger.plans.occurrence(plan.id, day(2026, 11, 25)).status,
        OccurrenceStatus.paid,
      );
      expect(ledger.loanRepayments(id).single.needsSplit, isTrue);
      expect(bank, isNotEmpty);
    });
  });
}
