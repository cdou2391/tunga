import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/accounts_screen.dart';
import 'package:tunga/fx/consolidated_total.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activities_screen.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String francs;
  late String dollars;
  final now = DateTime(2026, 11, 19, 12);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    // Made-up accounts and rates.
    francs = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 6, 1),
    );
    dollars = ledger.createAccount(
      name: 'Dollar account',
      type: TrackedAccountType.bank,
      currency: 'USD',
      openingBalanceMinor: 10000,
      openedAt: DateTime(2026, 6, 1),
    );
  });

  tearDown(() => database.dispose());

  void publish() => ledger.rates.save(
    provider: 'Test',
    base: 'USD',
    effectiveAt: DateTime.utc(2026, 6, 1),
    rates: {'RWF': '1400'},
  );

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTungaTheme(), home: screen),
    );
    await tester.pumpAndSettle();
  }

  group('one figure across currencies', () {
    test('only when there is more than one, and every rate is there', () {
      expect(combinedTotal({'RWF': 5000}, 'RWF', ledger.rates), isNull);
      expect(
        combinedTotal({'RWF': 5000, 'USD': 100}, 'RWF', ledger.rates),
        isNull,
      );
      publish();
      final total = combinedTotal(
        {'RWF': 5000, 'USD': 100},
        'RWF',
        ledger.rates,
      )!;
      expect(total.total.minor, 5000 + 1400);
      // A currency with nothing in it doesn't make it mixed.
      expect(
        combinedTotal({'RWF': 5000, 'USD': 0}, 'RWF', ledger.rates),
        isNull,
      );
    });

    testWidgets('Accounts adds the balances up', (tester) async {
      publish();
      await pump(tester, AccountsScreen(ledger: ledger));

      expect(find.text('TOTAL BALANCE'), findsOneWidget);
      // RWF 500,000 and USD 100 at 1,400.
      expect(find.text('640,000'), findsOneWidget);
      expect(
        find.text("RWF 500,000 · USD 100.00, at today's rates"),
        findsOneWidget,
      );
    });

    testWidgets('without a rate, each currency stays on its own', (
      tester,
    ) async {
      await pump(tester, AccountsScreen(ledger: ledger));

      expect(find.text('TOTAL BALANCE'), findsNothing);
      expect(find.text('BALANCES BY CURRENCY'), findsOneWidget);
    });

    testWidgets('Loans adds what is left up', (tester) async {
      publish();
      ledger.addLoan(
        name: 'Franc loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 100000,
      );
      ledger.addLoan(
        name: 'Dollar loan',
        lender: 'Test Bank',
        currency: 'USD',
        outstandingMinor: 5000,
      );
      await pump(tester, LoansScreen(ledger: ledger, now: () => now));

      // RWF 100,000 and USD 50 at 1,400.
      expect(find.text('170,000'), findsOneWidget);
      expect(find.text("Across 2 loans · at today's rates"), findsOneWidget);
    });

    testWidgets('Planned payments adds what is due up', (tester) async {
      publish();
      ledger.plans.add(
        title: 'Rent',
        amountMinor: 100000,
        firstDueOn: calendarDay(2026, 11, 25),
      );
      ledger.plans.add(
        title: 'Software',
        amountMinor: 1100,
        currency: 'USD',
        firstDueOn: calendarDay(2026, 11, 26),
      );
      await pump(tester, PlannedPaymentsScreen(ledger: ledger, now: () => now));

      // RWF 100,000 and USD 11 at 1,400.
      // Still to go, and all this month comes to, since none is paid yet.
      expect(find.text('RWF 115,400'), findsNWidgets(2));
      expect(find.text('2 payments to go'), findsOneWidget);
    });

    testWidgets('Activity adds spending up', (tester) async {
      publish();
      ledger.recordManualPayment(
        accountId: francs,
        amountMinor: 20000,
        idempotencyKey: 'rwf',
        occurredAt: DateTime(2026, 11, 3),
      );
      ledger.recordManualPayment(
        accountId: dollars,
        amountMinor: 1000,
        idempotencyKey: 'usd',
        occurredAt: DateTime(2026, 11, 4),
      );
      await pump(
        tester,
        ActivitiesScreen(
          ledger: ledger,
          showsCalendar: true,
          initialMonth: now,
          now: () => now,
        ),
      );

      // RWF 20,000 and USD 10 at 1,400.
      expect(find.text('RWF 34,000'), findsOneWidget);
    });
  });

  group('the Insights tabs', () {
    Future<void> pumpInsights(WidgetTester tester) => pump(
      tester,
      InsightsScreen(
        ledger: ledger,
        privacyStore: FakePrivacyStore(),
        now: () => now,
      ),
    );

    testWidgets('a swipe moves between them', (tester) async {
      await pumpInsights(tester);
      expect(find.text('NET SO FAR'), findsOneWidget);

      await tester.fling(find.text('NET SO FAR'), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Last 6 months'), findsOneWidget);

      await tester.fling(find.text('In and out'), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('NET WORTH'), findsOneWidget);

      await tester.fling(find.text('NET WORTH'), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('SAFE TO SPEND'), findsWidgets);

      // Past the last tab, nothing happens.
      await tester.fling(
        find.text('SAFE TO SPEND').first,
        const Offset(-300, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('SAFE TO SPEND'), findsWidgets);

      await tester.fling(
        find.text('SAFE TO SPEND').first,
        const Offset(300, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('NET WORTH'), findsOneWidget);
    });

    testWidgets('Trends and Progress cover 3, 6, 9 or 12 months', (
      tester,
    ) async {
      await pumpInsights(tester);
      await tester.tap(find.text('Trends'));
      await tester.pumpAndSettle();
      expect(find.text('Last 6 months'), findsOneWidget);

      await tester.tap(find.text('Last 6 months'));
      await tester.pumpAndSettle();
      for (final span in [3, 6, 9, 12]) {
        expect(find.text('Last $span months'), findsWidgets);
      }
      await tester.tap(find.text('Last 3 months').last);
      await tester.pumpAndSettle();
      expect(find.text('Last 3 months'), findsOneWidget);
      // September to November.
      for (final month in ['Sep', 'Oct', 'Nov']) {
        expect(find.text(month), findsOneWidget);
      }
      expect(find.text('Aug'), findsNothing);

      // Progress keeps its own choice.
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      expect(find.text('Last 12 months'), findsOneWidget);
    });
  });
}
