import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/insights/insights_tabs.dart';
import 'package:ranga/insights/progress.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/planned/due_dates.dart';
import 'package:ranga/planned/planned_types.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  final now = DateTime(2026, 11, 19, 12);
  var key = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 5, 1),
    );
  });
  tearDown(() => database.dispose());

  void plan(
    String title,
    String currency,
    int amount, {
    Repeat repeat = Repeat.monthly,
    PlanDirection direction = PlanDirection.payment,
  }) {
    ledger.plans.add(
      title: title,
      currency: currency,
      amountMinor: amount,
      firstDueOn: calendarDay(2026, 11, 20),
      repeat: repeat,
      direction: direction,
    );
  }

  String account(String currency) => ledger.createAccount(
    name: '$currency account',
    type: TrackedAccountType.bank,
    currency: currency,
    openingBalanceMinor: 100000,
    openedAt: DateTime(2026, 5, 1),
  );

  void spend(
    String accountId,
    int month,
    int amount, {
    String payee = 'Test Gym',
  }) {
    ledger.recordManualPayment(
      accountId: accountId,
      amountMinor: amount,
      counterpartyName: payee,
      idempotencyKey: 'fx-spend:${key++}',
      occurredAt: DateTime(2026, month, 5, 12),
    );
  }

  void rate({DateTime? at}) => ledger.rates.save(
    provider: 'Test',
    base: 'USD',
    rates: {'RWF': '1400'},
    effectiveAt: at ?? DateTime(2026, 5, 1),
  );

  Progress progress({String currency = 'RWF'}) => loadProgress(
    ledger: ledger,
    now: now,
    currency: currency,
    firstTransactionAt: ledger.firstTransactionAt(),
  );

  test(
    'a missing planned rate withholds the total and recovers when available',
    () {
      plan('Internet', 'RWF', 10000);
      plan('USD subscription', 'USD', 1000);

      final before = progress();
      expect(before.recurring.map((cost) => cost.name), ['Internet']);
      expect(before.recurringMissing, {'USD'});
      expect(before.isRecurringComplete, isFalse);
      expect(before.recurringMonthly, isNull);

      rate();
      final after = progress();
      expect(after.recurring.map((cost) => cost.name), [
        'USD subscription',
        'Internet',
      ]);
      expect(after.recurringMissing, isEmpty);
      expect(after.isRecurringComplete, isTrue);
      expect(after.recurringMonthly, 24000);
    },
  );

  test(
    'all missing plans remain incomplete even when the converted list is empty',
    () {
      plan('USD subscription', 'USD', 1000);
      plan('EUR subscription', 'EUR', 1000);
      plan('Another USD subscription', 'USD', 2000);

      final found = progress();
      expect(found.recurring, isEmpty);
      expect(found.recurringMissing, {'EUR', 'USD'});
      expect(found.recurringMonthly, isNull);
    },
  );

  test('a small yearly cost cannot round away its required exchange rate', () {
    plan('Yearly foreign cost', 'USD', 1, repeat: Repeat.yearly);
    expect(progress().recurringMissing, {'USD'});
    expect(progress().recurringMonthly, isNull);

    rate();
    // USD 0.01 is RWF 14 a year, or one whole franc per month.
    expect(progress().recurringMonthly, 1);
  });

  test('small weekly foreign costs are not lost to intermediate rounding', () {
    plan('Weekly cost', 'RWF', 2, repeat: Repeat.weekly);
    expect(progress(currency: 'USD').recurringMissing, {'RWF'});
    rate();
    expect(progress(currency: 'USD').recurringMonthly, 1);
    // Preserve the existing same-currency whole-minor-unit normalization.
    expect(progress().recurringMonthly, 8);
  });

  test(
    'one-time payments and expected income do not require recurring-cost rates',
    () {
      plan('Foreign once', 'USD', 1000, repeat: Repeat.once);
      plan('Foreign salary', 'USD', 100000, direction: PlanDirection.income);
      plan('Internet', 'RWF', 10000);

      expect(progress().recurringMissing, isEmpty);
      expect(progress().recurringMonthly, 10000);
    },
  );

  test('missing historical rates withhold detection and recover without duplicate costs', () {
    final dollars = account('USD');
    for (var month = 7; month <= 10; month++) {
      spend(dollars, month, 1000);
    }

    final before = progress();
    expect(before.recurring, isEmpty);
    expect(before.recurringMissing, {'USD'});
    expect(before.recurringMonthly, isNull);

    rate();
    final after = progress();
    expect(after.recurring.single.name, 'Test Gym');
    expect(after.recurring.single.isPlanned, isFalse);
    expect(after.recurringMissing, isEmpty);
    expect(after.recurringMonthly, 14000);
  });

  test('missing pieces cannot understate a mixed-currency monthly payee', () {
    final dollars = account('USD');
    for (var month = 7; month <= 10; month++) {
      spend(wallet, month, 5000);
      spend(dollars, month, 1000);
    }

    expect(progress().recurring, isEmpty);
    expect(progress().recurringMonthly, isNull);
    expect(progress().recurringMissing, {'USD'});

    rate();
    expect(progress().recurring.single.monthlyMinor, 19000);
    expect(progress().recurringMonthly, 19000);
  });

  test(
    'an unconvertible fourth month cannot manufacture three steady months',
    () {
      final dollars = account('USD');
      for (var month = 7; month <= 9; month++) {
        spend(wallet, month, 5000);
      }
      spend(dollars, 10, 1000);

      expect(progress().recurring, isEmpty);
      expect(progress().recurringMonthly, isNull);
      expect(progress().recurringMissing, {'USD'});

      rate();
      // The fourth payment is RWF 14,000, so this payee isn't steady.
      expect(progress().recurring, isEmpty);
      expect(progress().recurringMissing, isEmpty);
      expect(progress().recurringMonthly, 0);
    },
  );

  test('today\'s rate cannot stand in for missing historical rates', () {
    final dollars = account('USD');
    for (var month = 7; month <= 10; month++) {
      spend(dollars, month, 1000);
    }
    rate(at: now);

    expect(progress().recurringMissing, {'USD'});
    expect(progress().recurringMonthly, isNull);

    rate();
    expect(progress().recurringMissing, isEmpty);
    expect(progress().recurringMonthly, 14000);
  });

  test(
    'unplanned one-off and current-month payments do not block the total',
    () {
      final dollars = account('USD');
      spend(dollars, 10, 1000, payee: 'One-off shop');
      spend(dollars, 11, 1000, payee: 'Current shop');
      plan('Internet', 'RWF', 10000);

      expect(progress().recurringMissing, isEmpty);
      expect(progress().recurringMonthly, 10000);
    },
  );

  test(
    'a payee already covered by a plan does not add historical missing rates',
    () {
      final dollars = account('USD');
      for (var month = 7; month <= 10; month++) {
        spend(dollars, month, 1000);
      }
      plan('Test Gym', 'RWF', 10000);

      expect(progress().recurringMissing, isEmpty);
      expect(progress().recurringMonthly, 10000);
      expect(progress().recurring.single.isPlanned, isTrue);
    },
  );

  test('completeness is checked against the selected reporting currency', () {
    plan('Internet', 'RWF', 10000);
    plan('USD subscription', 'USD', 1000);

    final dollars = progress(currency: 'USD');
    expect(dollars.recurringMissing, {'RWF'});
    expect(dollars.recurringMonthly, isNull);

    rate();
    expect(progress(currency: 'USD').isRecurringComplete, isTrue);
    expect(progress(currency: 'USD').recurringMonthly, 1714);
  });

  Future<void> showProgress(
    WidgetTester tester, {
    bool hidden = false,
    bool compact = false,
    ValueChanged<RecurringCost>? onPlan,
  }) async {
    tester.view.physicalSize = compact
        ? const Size(320, 640)
        : const Size(400, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(compact ? 2 : 1)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProgressView(
              progress: progress(),
              isHidden: hidden,
              onPlan: onPlan ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('partial planned totals are withheld until rates are restored', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    plan('Internet', 'RWF', 10000);
    plan('USD subscription', 'USD', 1000);
    await showProgress(tester);

    expect(find.text('Recurring'), findsOneWidget);
    expect(find.text('Total unavailable'), findsOneWidget);
    expect(find.text('RWF 10,000 a month'), findsNothing);
    expect(
      find.textContaining('Missing exchange rates for USD.'),
      findsOneWidget,
    );

    rate();
    await showProgress(tester);
    expect(find.text('Total unavailable'), findsNothing);
    expect(find.textContaining('Missing exchange rates'), findsNothing);
    expect(find.text('RWF 24,000 a month'), findsOneWidget);
    expect(find.text('USD subscription'), findsOneWidget);
  });

  testWidgets(
    'missing-only costs still show a section and sorted unique currencies',
    (tester) async {
      addTearDown(tester.view.reset);
      plan('USD subscription', 'USD', 1000);
      plan('EUR subscription', 'EUR', 1000);
      plan('Another USD subscription', 'USD', 2000);
      await showProgress(tester);

      expect(find.text('Recurring'), findsOneWidget);
      expect(find.text('Total unavailable'), findsOneWidget);
      expect(
        find.textContaining('Missing exchange rates for EUR, USD.'),
        findsOneWidget,
      );
      expect(find.text('RWF 0 a month'), findsNothing);
    },
  );

  testWidgets(
    'a partial detected payee cannot be planned at an understated amount',
    (tester) async {
      addTearDown(tester.view.reset);
      final dollars = account('USD');
      for (var month = 7; month <= 10; month++) {
        spend(wallet, month, 5000);
        spend(dollars, month, 1000);
      }
      RecurringCost? selected;
      await showProgress(tester, onPlan: (cost) => selected = cost);
      expect(find.text('Plan it'), findsNothing);
      expect(find.text('Total unavailable'), findsOneWidget);

      rate();
      await showProgress(tester, onPlan: (cost) => selected = cost);
      expect(find.text('RWF 19,000 a month'), findsOneWidget);
      await tester.ensureVisible(find.text('Plan it'));
      await tester.tap(find.text('Plan it'));
      expect(selected?.monthlyMinor, 19000);
    },
  );

  for (final hidden in [false, true]) {
    testWidgets(
      'missing-rate disclosure fits a compact phone at large text, hidden=$hidden',
      (tester) async {
        addTearDown(tester.view.reset);
        plan('Internet', 'RWF', 10000);
        plan('USD subscription', 'USD', 1000);
        await showProgress(tester, hidden: hidden, compact: true);

        expect(find.text('Total unavailable'), findsOneWidget);
        expect(
          find.textContaining('Missing exchange rates for USD.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        if (hidden) {
          expect(find.textContaining(RegExp(r'\d{1,3},\d{3}')), findsNothing);
        }
      },
    );
  }
}
