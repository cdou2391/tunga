import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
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

  testWidgets('money lent now is added under Owed to you', (tester) async {
    ledger.addLoan(
      name: 'Staff loan',
      lender: 'Test Bank',
      currency: 'RWF',
      outstandingMinor: 500000,
    );
    await pump(tester, LoansScreen(ledger: ledger, now: () => now));
    expect(find.text('Staff loan'), findsOneWidget);

    await tap(tester, find.text('Owed to you'));
    expect(find.text('Nobody owes you yet'), findsOneWidget);
    expect(find.text('Staff loan'), findsNothing);

    await tap(tester, find.text('Add money lent'));
    await tester.enterText(field('Name'), 'Loan to Eric');
    await tester.enterText(field('Borrower'), 'Test Person');
    await tap(tester, find.text('Lent now'));
    await tester.enterText(field('Amount lent'), '150000');
    expect(find.text('Repaid through MoMo'), findsNothing);
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Add money lent'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, find.widgetWithText(FilledButton, 'Add money lent'));

    expect(find.text('Loan to Eric'), findsOneWidget);
    expect(find.text('Lent to Test Person'), findsOneWidget);
    expect(find.text('TOTAL OWED TO YOU'), findsOneWidget);
    expect(ledger.balanceOf(bank), 2000000 - 150000);
    expect(ledger.loansOwedToYou(), {'RWF': 150000});
  });

  testWidgets('a repayment is recorded as money received', (tester) async {
    final id = ledger.addLoan(
      name: 'Loan to Eric',
      lender: 'Test Person',
      currency: 'RWF',
      outstandingMinor: 100000,
      originalMinor: 100000,
      direction: LoanDirection.lent,
    );
    await pump(
      tester,
      LoanDetailScreen(ledger: ledger, loanId: id, now: () => now),
    );
    expect(find.text('OWED TO YOU'), findsOneWidget);
    expect(find.text('of RWF 100,000 lent to Test Person'), findsOneWidget);

    await tap(tester, find.text('Record money received'));
    expect(find.text('Into'), findsOneWidget);
    await tester.enterText(field('Amount received'), '40000');
    await tap(tester, find.text('Save repayment'));

    expect(ledger.loan(id).outstandingMinor, 60000);
    expect(ledger.balanceOf(bank), 2040000);
    expect(find.text('RWF 40,000 received'), findsOneWidget);
    expect(find.text('40% repaid'), findsOneWidget);
  });

  testWidgets('both lists fit a small phone at 2.0x text', (tester) async {
    ledger.addLoan(
      name: 'Loan to Eric',
      lender: 'Test Person',
      currency: 'RWF',
      outstandingMinor: 100000,
      originalMinor: 150000,
      direction: LoanDirection.lent,
    );
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: LoansScreen(
          ledger: ledger,
          initialDirection: LoanDirection.lent,
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Loan to Eric'), findsOneWidget);

    await tap(tester, find.text('You owe'));
    expect(tester.takeException(), isNull);
    expect(find.text('Know what you owe'), findsOneWidget);
  });
}
