import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activities_screen.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late FakePrivacyStore privacy;
  // Midday on 14 Nov 2026, by the phone's clock.
  final now = DateTime(2026, 11, 14, 12);
  var key = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    privacy = FakePrivacyStore();
  });

  tearDown(() => database.dispose());

  String account(String name, TrackedAccountType type, DateTime opened) =>
      ledger.createAccount(
        name: name,
        type: type,
        institution: type == TrackedAccountType.cash ? null : 'My bank',
        openingBalanceMinor: 500000,
        openedAt: opened,
      );

  void spend(
    String wallet,
    int amount,
    String category,
    DateTime at, {
    int fee = 0,
  }) => ledger.recordManualPayment(
    accountId: wallet,
    amountMinor: amount,
    feeMinor: fee,
    categoryId: 'category:$category',
    counterpartyName: 'Payee',
    idempotencyKey: 'pay:${key++}',
    occurredAt: at,
  );

  /// Made-up money: October, then November with six categories, a transfer
  /// fee, a loan repayment and a plan still due.
  void fixture({DateTime? opened}) {
    final start = opened ?? DateTime(2026, 9, 1);
    final wallet = account('MoMo', TrackedAccountType.mobileWallet, start);
    final bank = account('Bank', TrackedAccountType.bank, start);
    ledger.recordIncome(
      accountId: bank,
      amountMinor: 850000,
      idempotencyKey: 'salary:oct',
      occurredAt: DateTime(2026, 10, 2),
    );
    spend(wallet, 30000, 'food', DateTime(2026, 10, 3), fee: 250);
    spend(wallet, 5000, 'transport', DateTime(2026, 10, 20));
    ledger.recordIncome(
      accountId: bank,
      amountMinor: 850000,
      idempotencyKey: 'salary:nov',
      occurredAt: DateTime(2026, 11, 2),
    );
    spend(wallet, 12500, 'food', DateTime(2026, 11, 3));
    spend(wallet, 2000, 'transport', DateTime(2026, 11, 5));
    spend(wallet, 24000, 'shopping', DateTime(2026, 11, 6));
    spend(wallet, 9000, 'health', DateTime(2026, 11, 8));
    spend(wallet, 15000, 'family', DateTime(2026, 11, 10));
    spend(wallet, 30000, 'entertainment', DateTime(2026, 11, 12));
    ledger.recordTransfer(
      fromAccountId: bank,
      toAccountId: wallet,
      amountMinor: 100000,
      feeMinor: 1500,
      idempotencyKey: 'move',
      occurredAt: DateTime(2026, 11, 6),
    );
    final loan = ledger.addLoan(
      name: 'Car loan',
      lender: 'My bank',
      currency: 'RWF',
      outstandingMinor: 3000000,
    );
    ledger.recordLoanRepayment(
      loanId: loan,
      accountId: bank,
      amountMinor: 150000,
      idempotencyKey: 'repay',
      occurredAt: DateTime(2026, 11, 8),
    );
    ledger.plans.add(
      title: 'Internet',
      amountMinor: 25000,
      firstDueOn: calendarDay(2026, 11, 20),
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(400, 3000),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: InsightsScreen(
          ledger: ledger,
          privacyStore: privacy,
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('the month in figures, counted the same way as Activity', (
    tester,
  ) async {
    fixture();
    await pump(tester);

    expect(find.text('Nov 2026'), findsOneWidget);
    expect(find.text('NET SO FAR'), findsOneWidget);
    expect(find.text('606,000'), findsOneWidget);
    expect(
      find.text('RWF 850,000 in · RWF 244,000 out · 1 – 14 Nov'),
      findsOneWidget,
    );
    expect(find.text('Received'), findsOneWidget);
    // Six categories and the transfer's fee; not the loan repayment.
    expect(find.text('Spent'), findsOneWidget);
    expect(find.text('RWF 94,000'), findsOneWidget);
    expect(find.text('Loan payments'), findsOneWidget);
    expect(find.text('RWF 150,000'), findsOneWidget);
    // With the RWF 25,000 still due.
    expect(find.text('RWF 269,000 this month'), findsOneWidget);
    // Against 30,250 by 14 October.
    expect(
      find.text('RWF 63,750 more than this time in October'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: ActivitiesScreen(
          ledger: ledger,
          showsCalendar: true,
          // The whole month, as Insights counts it.
          initialMonth: now,
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Spent counts the loan payment, as Insights' money out does.
    expect(find.text('RWF 244,000'), findsOneWidget);
    expect(find.text('RWF 850,000'), findsWidgets);
    expect(find.textContaining('Loan payments'), findsNothing);
  });

  testWidgets('months go back to the first transaction and up to this one', (
    tester,
  ) async {
    fixture();
    await pump(tester);

    IconButton arrow(String tooltip) => tester.widget<IconButton>(
      find
          .widgetWithIcon(
            IconButton,
            tooltip == 'Next month' ? Icons.chevron_right : Icons.chevron_left,
          )
          .first,
    );
    expect(arrow('Next month').onPressed, isNull);

    await tap(tester, find.byTooltip('Previous month'));
    expect(find.text('Oct 2026'), findsOneWidget);
    expect(find.text('NET IN OCTOBER 2026'), findsOneWidget);
    expect(find.text('814,750'), findsOneWidget);
    expect(
      find.text('RWF 850,000 in · RWF 35,250 out · 1 – 31 Oct'),
      findsOneWidget,
    );
    // A past month makes no comparison, and looks ahead to nothing.
    expect(find.textContaining('than this time'), findsNothing);
    expect(find.textContaining('If everything lands'), findsNothing);

    await tap(tester, find.byTooltip('Previous month'));
    expect(find.text('Sep 2026'), findsOneWidget);
    expect(arrow('Previous month').onPressed, isNull);
  });

  testWidgets('a category opens Activity for that month and category', (
    tester,
  ) async {
    fixture();
    await pump(tester);

    await tap(tester, find.text('Groceries'));

    expect(find.byType(ActivitiesScreen), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('RWF 12,500'), findsOneWidget);
    expect(find.textContaining('Entertainment'), findsNothing);
  });

  testWidgets('the five biggest categories, then all of them', (tester) async {
    fixture();
    await pump(tester);

    expect(find.text('Entertainment'), findsOneWidget);
    expect(find.text('RWF 30,000 · 32%', findRichText: true), findsOneWidget);
    expect(find.text('Other fees'), findsNothing);
    expect(find.text('Transport'), findsNothing);

    await tap(tester, find.text('See all'));
    expect(find.text('Other fees'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget);
    expect(find.text('Car loan'), findsNothing);
  });

  testWidgets('still due, against recorded balances, opens Planned payments', (
    tester,
  ) async {
    fixture();
    await pump(tester);

    expect(find.text('Still due'), findsOneWidget);
    expect(
      find.text('1 planned payment · next 20 Nov', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('IF EVERYTHING LANDS BY 30 NOV'), findsOneWidget);
    expect(find.text('+RWF 581,000'), findsOneWidget);
    expect(find.text('RWF 606,000 so far − RWF 25,000 due'), findsOneWidget);
    expect(find.text('Covered by recorded balances'), findsOneWidget);

    await tap(tester, find.text('Still due'));
    expect(find.byType(PlannedPaymentsScreen), findsOneWidget);
  });

  testWidgets('fees, and a way to see them in Activity', (tester) async {
    fixture();
    await pump(tester);

    expect(find.text('RWF 1,500'), findsOneWidget);
    expect(find.text('1 charge'), findsOneWidget);

    await tap(tester, find.text('Fees').last);
    expect(find.byType(ActivitiesScreen), findsOneWidget);
    expect(find.text('Fees'), findsWidgets);
  });

  testWidgets('hiding amounts hides every one, spoken ones too', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    fixture();
    ledger.plans.add(
      title: 'Salary',
      amountMinor: 500000,
      firstDueOn: calendarDay(2026, 11, 25),
      direction: PlanDirection.income,
    );
    await pump(tester);
    expect(find.text('Salary'), findsOneWidget);

    await tap(tester, find.byTooltip('Hide amounts'));

    final amount = RegExp(r'\d{1,3},\d{3}');
    expect(find.textContaining(amount), findsNothing);
    expect(find.bySemanticsLabel(amount), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(privacy.hidden, isTrue);
    semantics.dispose();
  });

  testWidgets('the pace chart has a spoken summary', (tester) async {
    final semantics = tester.ensureSemantics();
    fixture();
    await pump(tester);

    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Spending through the month\. RWF 94,000 by day 14\. '
          r'October: RWF 30,250 by day 14\.$',
        ),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('with history only from this month, nothing is compared', (
    tester,
  ) async {
    fixture(opened: DateTime(2026, 10, 15));
    await pump(tester);

    expect(find.textContaining('than this time'), findsNothing);
    expect(find.text('October'), findsNothing);
  });

  group('over budget', () {
    void budget(String name, int limit, String category) =>
        ledger.budgets.create(
          name: name,
          currency: 'RWF',
          amountMinor: limit,
          categoryIds: ['category:$category'],
        );

    testWidgets('lists only the budgets past their limit', (tester) async {
      fixture();
      budget('Going out', 20000, 'entertainment');
      budget('Weekly shop', 50000, 'food');
      await pump(tester);

      expect(find.text('Over budget'), findsOneWidget);
      expect(find.text('Going out'), findsOneWidget);
      expect(find.text('RWF 10,000 over'), findsOneWidget);
      expect(find.text('Weekly shop'), findsNothing);
    });

    testWidgets('is left out when none is over', (tester) async {
      fixture();
      budget('Weekly shop', 50000, 'food');
      await pump(tester);

      expect(find.text('Over budget'), findsNothing);
    });
  });

  group('expected income', () {
    String income(String title, int amount, DateTime due) => ledger.plans.add(
      title: title,
      amountMinor: amount,
      firstDueOn: due,
      direction: PlanDirection.income,
    );

    testWidgets('still expected, apart from the month\'s figures', (
      tester,
    ) async {
      fixture();
      income('Salary', 500000, calendarDay(2026, 11, 25));
      await pump(tester);

      expect(find.text('RWF 1,350,000 expected'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(
        find.text('Expected 25 Nov · in 11 days', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('RWF 500,000'), findsOneWidget);
      // The figures count only money that moved.
      expect(find.text('606,000'), findsOneWidget);
      expect(find.text('+RWF 1,081,000'), findsOneWidget);
      expect(
        find.text('RWF 606,000 so far + RWF 500,000 expected − RWF 25,000 due'),
        findsOneWidget,
      );
      expect(find.text('Covered by recorded balances'), findsOneWidget);
    });

    testWidgets('covered once it arrives, or short even with it', (
      tester,
    ) async {
      account('MoMo', TrackedAccountType.mobileWallet, DateTime(2026, 9, 1));
      income('Salary', 300000, calendarDay(2026, 11, 25));
      final rent = ledger.plans.add(
        title: 'Rent',
        amountMinor: 700000,
        firstDueOn: calendarDay(2026, 11, 28),
      );
      await pump(tester);
      expect(find.text('Covered once Salary arrives · 25 Nov'), findsOneWidget);

      ledger.plans.changeSchedule(
        id: rent,
        from: calendarDay(2026, 11, 20),
        repeat: Repeat.once,
        amountMinor: 700000,
      );
      await tester.pumpWidget(const SizedBox());
      await pump(tester);
      expect(
        find.text('RWF 200,000 short, even with expected income'),
        findsOneWidget,
      );
    });

    testWidgets('a past month says what came as expected', (tester) async {
      fixture();
      final salary = income('Salary', 850000, calendarDay(2026, 10, 2));
      ledger.plans.settle(
        planId: salary,
        dueOn: calendarDay(2026, 10, 2),
        transactionId: ledger.transactionIdForKey('salary:oct')!,
        amountMinor: 850000,
      );
      income('Gift', 40000, calendarDay(2026, 10, 10));
      await pump(tester);
      await tap(tester, find.byTooltip('Previous month'));

      expect(
        find.text('Expected 2 Oct · Received', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('Expected 10 Oct · Not received', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('RWF 40,000 to come'), findsOneWidget);
    });
  });

  testWidgets('with nothing recorded, it says so', (tester) async {
    await pump(tester);

    expect(find.text('Nothing recorded yet.'), findsOneWidget);
    expect(find.textContaining('RWF'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('fits a small phone at large text, dark=$dark', (tester) async {
      TungaColors.use(dark ? darkPalette : lightPalette);
      addTearDown(() => TungaColors.use(lightPalette));
      fixture();
      await pump(tester, size: const Size(320, 640), scale: 2);

      final list = find.byType(Scrollable).first;
      for (var step = 0; step < 30; step++) {
        await tester.drag(list, const Offset(0, -300));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Fees'), findsWidgets);
    });
  }
}
