import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/insights/progress.dart';
import 'package:tunga/insights/trends.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String bank;
  // Midday on 19 Nov 2026, by the phone's clock.
  final now = DateTime(2026, 11, 19, 12);
  var key = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      openingBalanceMinor: 100000,
      openedAt: DateTime(2026, 5, 1),
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Test Bank',
      openingBalanceMinor: 400000,
      openedAt: DateTime(2026, 5, 1),
    );
  });

  tearDown(() => database.dispose());

  void income(int amount, DateTime at) => ledger.recordIncome(
    accountId: bank,
    amountMinor: amount,
    idempotencyKey: 'in:${key++}',
    occurredAt: at,
  );

  void spend(
    int amount,
    DateTime at, {
    String category = 'shopping',
    String? payee,
    String? beneficiary,
    int fee = 0,
    String? account,
  }) => ledger.recordManualPayment(
    accountId: account ?? wallet,
    amountMinor: amount,
    feeMinor: fee,
    categoryId: 'category:$category',
    counterpartyName: payee,
    beneficiaryId: beneficiary,
    idempotencyKey: 'out:${key++}',
    occurredAt: at,
  );

  Trends trends() => loadTrends(
    ledger: ledger,
    now: now,
    currency: 'RWF',
    firstTransactionAt: ledger.firstTransactionAt(),
  );

  Progress progress() => loadProgress(
    ledger: ledger,
    now: now,
    currency: 'RWF',
    firstTransactionAt: ledger.firstTransactionAt(),
  );

  // Made-up months: the same salary, groceries and shop each month.
  void usualMonths() {
    for (var month = 6; month <= 11; month++) {
      income(500000, DateTime(2026, month, 2));
      spend(40000, DateTime(2026, month, 5), category: 'food');
      spend(20000, DateTime(2026, month, 9), payee: 'Test Shop');
    }
  }

  group('trends', () {
    test('six months, averaged over the whole ones only', () {
      usualMonths();

      final found = trends();
      expect(found.months.map((m) => m.month.month), [6, 7, 8, 9, 10, 11]);
      expect(found.months.last.isCurrent, isTrue);
      expect(found.months.first.moneyIn, 500000);
      expect(found.months.first.moneyOut, 60000);
      // June to October; November isn't over.
      expect(found.wholeMonths, hasLength(5));
      expect(found.averageIn, 500000);
      expect(found.averageOut, 60000);
    });

    test('history from mid-month makes that month partial', () {
      // A fresh start, opened mid-October.
      database.dispose();
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now.toUtc());
      bank = ledger.createAccount(
        name: 'Bank',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 0,
        openedAt: DateTime(2026, 10, 15),
      );
      wallet = bank;
      income(500000, DateTime(2026, 10, 15));
      spend(10000, DateTime(2026, 10, 20));

      final found = trends();
      expect(found.months.map((m) => m.month.month), [10, 11]);
      expect(found.wholeMonths, isEmpty);
      expect(found.averageIn, isNull);
    });

    test('the biggest changes are last month against the months before', () {
      usualMonths();
      // October: much more shopping, no transport change worth telling.
      spend(90000, DateTime(2026, 10, 12), category: 'shopping');

      final found = trends();
      expect(found.comparedMonth, DateTime(2026, 10));
      final change = found.changes.first;
      expect(change.name, 'Shopping');
      // The usual shop payment, and this one on top.
      expect(change.amount, 110000);
      expect(change.usual, 20000);
      expect(change.percent, 450);
      // Groceries didn't move, so they aren't a change.
      expect(found.changes.map((c) => c.name), isNot(contains('Groceries')));
    });

    test('payees are beneficiaries, else names exactly as recorded', () {
      final landlord = ledger.beneficiaries.add(
        name: 'Test Landlord',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
      spend(150000, DateTime(2026, 10, 1), beneficiary: landlord, payee: 'X');
      spend(150000, DateTime(2026, 11, 1), beneficiary: landlord, payee: 'Y');
      spend(5000, DateTime(2026, 11, 3), payee: 'Test Shop');
      spend(3000, DateTime(2026, 11, 4), payee: 'test shop');

      final payees = trends().payees;
      expect(payees.first.name, 'Test Landlord');
      expect(payees.first.amount, 300000);
      expect(payees.first.payments, 2);
      // Similar names stay apart.
      expect(
        payees.map((p) => p.name),
        containsAll(['Test Shop', 'test shop']),
      );
    });

    test('fees are counted by the account they came from', () {
      spend(10000, DateTime(2026, 11, 3), fee: 200);
      spend(10000, DateTime(2026, 11, 4), fee: 300);
      spend(10000, DateTime(2026, 11, 5), fee: 1000, account: bank);

      final fees = trends().feesByAccount;
      expect(fees.map((f) => (f.name, f.amount, f.charged)), [
        ('Bank', 1000, 1),
        ('MoMo', 500, 2),
      ]);
      expect(trends().feeTotal, 1500);
    });
  });

  group('progress', () {
    test('net worth at each month end, ending now', () {
      income(100000, DateTime(2026, 6, 10));
      spend(50000, DateTime(2026, 9, 10));

      final points = progress().netWorth;
      expect(points.first.month, DateTime(2026, 5));
      expect(points.first.minor, 500000);
      expect(
        points.firstWhere((p) => p.month == DateTime(2026, 6)).minor,
        600000,
      );
      expect(points.last.minor, 550000);
      expect(progress().change, 50000);
      // Now is Home's net worth, loans and all.
      ledger.addLoan(
        name: 'Test loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 200000,
      );
      expect(progress().netWorth.last.minor, 350000);
      expect(progress().netWorth.last.minor, ledger.netWorth()['RWF']);
    });

    test('loan progress shows recorded principal and the share repaid', () {
      final id = ledger.addLoan(
        name: 'Test loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 300000,
        originalMinor: 400000,
        installmentMinor: 100000,
      );
      ledger.setLoanInstallments(
        loanId: id,
        amountMinor: 100000,
        firstDueOn: calendarDay(2026, 11, 25),
      );

      final loan = progress().loans.single;
      expect(loan.left.minor, 300000);
      expect(loan.repaidShare, 0.25);
      expect(loan.left.currency, 'RWF');
      expect(loan.name, 'Test loan');
    });

    test('a payee paid the same each month is spotted, unless planned', () {
      for (final (month, market) in [
        (7, 5000),
        (8, 20000),
        (9, 9000),
        (10, 30000),
      ]) {
        spend(15000, DateTime(2026, month, 3), payee: 'Test Gym');
        // Paid each month too, but never the same: not a fixed cost.
        spend(market, DateTime(2026, month, 6), payee: 'Market');
      }
      ledger.plans.add(
        title: 'Internet',
        amountMinor: 25000,
        firstDueOn: calendarDay(2026, 11, 20),
        repeat: Repeat.monthly,
      );

      var recurring = progress().recurring;
      expect(recurring.map((c) => (c.name, c.isPlanned)), [
        ('Internet', true),
        ('Test Gym', false),
      ]);
      expect(progress().recurringMonthly, 40000);

      ledger.plans.add(
        title: 'Test Gym',
        amountMinor: 15000,
        firstDueOn: calendarDay(2026, 12, 3),
        repeat: Repeat.monthly,
      );
      recurring = progress().recurring;
      expect(recurring.where((c) => !c.isPlanned), isEmpty);
    });
  });

  group('the tabs', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: InsightsScreen(
            ledger: ledger,
            privacyStore: FakePrivacyStore(),
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Month, Trends and Progress', (tester) async {
      usualMonths();
      await pump(tester);

      expect(find.text('NET SO FAR'), findsOneWidget);
      expect(find.text('Nov 2026'), findsOneWidget);

      await tester.tap(find.text('Trends'));
      await tester.pumpAndSettle();
      expect(find.text('AVERAGE MONTH'), findsOneWidget);
      expect(find.text('+440,000'), findsOneWidget);
      expect(
        find.text('RWF 500,000 in · RWF 60,000 out, June to October'),
        findsOneWidget,
      );
      expect(find.text('Last 6 months'), findsOneWidget);
      expect(find.text('Top payees'), findsOneWidget);
      expect(find.text('Test Shop'), findsOneWidget);

      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      expect(find.text('NET WORTH'), findsOneWidget);
      expect(find.text('Last 12 months'), findsOneWidget);
      // Test Shop is paid every month the same, without a plan.
      expect(find.text('Looks monthly · not planned'), findsOneWidget);
    });

    testWidgets('Plan it opens a planned payment, filled in', (tester) async {
      usualMonths();
      await pump(tester);
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Plan it'));
      await tester.tap(find.text('Plan it'));
      await tester.pumpAndSettle();

      expect(find.byType(PlanFormScreen), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Test Shop'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '20,000'), findsOneWidget);

      // Planned here, Home doesn't suggest it either.
      expect(ledger.discovery.isOpen('plan:name:Test Shop'), isTrue);
      await tester.ensureVisible(find.text('Add planned payment'));
      await tester.tap(find.text('Add planned payment'));
      await tester.pumpAndSettle();
      expect(ledger.discovery.isOpen('plan:name:Test Shop'), isFalse);
    });

    testWidgets('hiding amounts hides them on every tab', (tester) async {
      usualMonths();
      await pump(tester);
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.pumpAndSettle();
      final amount = RegExp(r'\d{1,3},\d{3}');
      for (final tab in ['Trends', 'Progress']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(find.textContaining(amount), findsNothing, reason: tab);
      }
    });

    for (final tab in ['Trends', 'Progress']) {
      testWidgets(' fits a small phone at large text', (tester) async {
        usualMonths();
        tester.view.physicalSize = const Size(320, 640);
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
            home: InsightsScreen(
              ledger: ledger,
              privacyStore: FakePrivacyStore(),
              now: () => now,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        final list = find.byType(Scrollable).first;
        for (var step = 0; step < 20; step++) {
          await tester.drag(list, const Offset(0, -300));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      });
    }
  });

  group('progress over time', () {
    testWidgets('a dollar account still has a history before rates', (
      tester,
    ) async {
      ledger.createAccount(
        name: 'Dollar account',
        type: TrackedAccountType.bank,
        currency: 'USD',
        openingBalanceMinor: 10000,
        openedAt: DateTime(2026, 5, 1),
      );
      // Rates only from today, as on a phone that fetched them recently.
      ledger.rates.save(
        provider: 'Test',
        base: 'USD',
        effectiveAt: now.toUtc(),
        rates: {'RWF': '1400'},
      );

      final points = progress().netWorth;
      expect(points.every((point) => point.minor != null), isTrue);
      // RWF 500,000 and USD 100 at the only rate there is.
      expect(points.first.minor, 500000 + 140000);
    });

    Future<void> openProgress(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: InsightsScreen(
            ledger: ledger,
            privacyStore: FakePrivacyStore(),
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, int months) async {
      await tester.tap(find.byTooltip('Choose how many months'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last $months months').last);
      await tester.pumpAndSettle();
    }

    testWidgets('the span changes how far back it looks', (tester) async {
      income(100000, DateTime(2026, 6, 10));
      income(100000, DateTime(2026, 9, 10));
      await openProgress(tester);

      // Twelve months asks for more than there is: from May.
      expect(
        find.text(
          'Your records start in May 2026, so this goes back no further',
        ),
        findsOneWidget,
      );
      await choose(tester, 3);
      // From the end of September, after both incomes.
      expect(
        find.textContaining('since the end of September 2026'),
        findsOneWidget,
      );
      expect(find.textContaining('Your records start'), findsNothing);

      await choose(tester, 6);
      expect(find.textContaining('since the end of June 2026'), findsOneWidget);
    });

    testWidgets('records from this month only say so', (tester) async {
      database.dispose();
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now.toUtc());
      ledger.createAccount(
        name: 'Bank',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 100000,
        openedAt: DateTime(2026, 11, 2),
      );
      await openProgress(tester);

      expect(
        find.text(
          'Your records start in November 2026. Each month that ends adds to '
          'the history.',
        ),
        findsOneWidget,
      );
    });
  });
}
