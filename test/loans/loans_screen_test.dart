import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String bank;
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
  });

  tearDown(() => database.dispose());

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTungaTheme(), home: screen),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder field(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(TextFormField));

  String staffLoan() => ledger.addLoan(
    name: 'Staff loan',
    lender: 'Test Bank',
    currency: 'RWF',
    outstandingMinor: 28859157,
    originalMinor: 28859157,
    rate: '7.5',
    installmentMinor: 569669,
  );

  testWidgets('adding a loan already had', (tester) async {
    await pump(tester, LoansScreen(ledger: ledger, now: () => now));
    expect(find.text('Know what you owe'), findsOneWidget);

    await tap(tester, find.text('Add a loan'));
    await tester.enterText(field('Name'), 'Staff loan');
    await tester.enterText(field('Lender'), 'Test Bank');
    await tester.enterText(field('Left to repay'), '23223645');
    await tester.enterText(field('Borrowed (optional)'), '28859157');
    await tester.enterText(field('Rate (optional)'), '7.5');
    await tester.scrollUntilVisible(
      find.text('Add loan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, find.text('Add loan'));

    expect(find.text('Staff loan'), findsOneWidget);
    expect(find.text('Test Bank · 7.5% a year'), findsOneWidget);
    expect(find.text('RWF 23,223,645'), findsOneWidget);
    expect(ledger.balanceOf(bank), 2000000);
  });

  testWidgets('adding a loan received now puts it in the account', (
    tester,
  ) async {
    await pump(tester, LoanFormScreen(ledger: ledger, now: () => now));

    await tester.enterText(field('Name'), 'Car loan');
    await tester.enterText(field('Lender'), 'Test Bank');
    await tap(tester, find.text('Received now'));
    await tester.enterText(field('Amount received'), '500000');
    await tester.scrollUntilVisible(
      find.text('Add loan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, find.text('Add loan'));

    expect(ledger.balanceOf(bank), 2500000);
    expect(ledger.loans().single.outstandingMinor, 500000);
  });

  testWidgets('a repayment with the balance after lowers the loan', (
    tester,
  ) async {
    final id = staffLoan();
    await pump(
      tester,
      LoanDetailScreen(ledger: ledger, loanId: id, now: () => now),
    );

    await tap(tester, find.text('Record repayment'));
    // The installment is filled in.
    expect(find.text('569,669'), findsOneWidget);
    await tester.enterText(field('Balance after (optional)'), '28431807');
    await tap(tester, find.text('Save repayment'));

    expect(find.text('28,431,807'), findsOneWidget);
    expect(
      find.text('Principal RWF 427,350 · Interest RWF 142,319'),
      findsOneWidget,
    );
    expect(find.text('RWF 427,350'), findsOneWidget);
  });

  testWidgets('one recorded without the split can be split later', (
    tester,
  ) async {
    final id = staffLoan();
    ledger.recordLoanRepayment(
      loanId: id,
      accountId: bank,
      amountMinor: 569669,
      idempotencyKey: 'repay:1',
    );
    await pump(
      tester,
      LoanDetailScreen(ledger: ledger, loanId: id, now: () => now),
    );

    await tap(tester, find.text('Split needed'));
    await tester.enterText(field('Balance after'), '28431807');
    await tap(tester, find.text('Save'));

    expect(ledger.loan(id).outstandingMinor, 28431807);
    expect(find.text('Split needed'), findsNothing);
  });

  testWidgets('fits a narrow phone at large text', (tester) async {
    final id = staffLoan();
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final screen in [
      LoansScreen(ledger: ledger, now: () => now),
      LoanDetailScreen(ledger: ledger, loanId: id, now: () => now),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: screen,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('the list totals what is left and shows the next payment', (
    tester,
  ) async {
    final staff = staffLoan();
    ledger.setLoanInstallments(
      loanId: staff,
      amountMinor: 569669,
      firstDueOn: calendarDay(2026, 11, 25),
    );
    ledger.addLoan(
      name: 'Phone loan',
      lender: 'Sample Lender',
      currency: 'RWF',
      outstandingMinor: 100000,
      repaidFromProvider: 'MTN MoMo',
    );
    await pump(tester, LoansScreen(ledger: ledger, now: () => now));

    expect(find.text('TOTAL LEFT TO REPAY'), findsOneWidget);
    expect(find.text('28,959,157'), findsOneWidget);
    expect(find.text('Across 2 loans'), findsOneWidget);
    expect(find.text('Next payment 25 Nov · Staff loan'), findsOneWidget);
    expect(find.text('0% repaid'), findsOneWidget);
    expect(find.text('Next due 25 Nov'), findsOneWidget);
    expect(find.byIcon(Icons.phone_android_outlined), findsOneWidget);

    await tap(tester, find.text('Next payment 25 Nov · Staff loan'));
    expect(find.text('LEFT TO REPAY'), findsOneWidget);
  });
}
