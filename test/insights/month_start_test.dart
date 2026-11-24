import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/accounts/account_period.dart';
import 'package:ranga/insights/insights_screen.dart';
import 'package:ranga/insights/month_bounds.dart';
import 'package:ranga/insights/month_start_setting.dart';
import 'package:ranga/insights/trends.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  tearDown(() => monthStart = MonthStart.first);

  group('months from the 1st', () {
    test('are calendar months', () {
      final bounds = monthBounds(DateTime(2026, 11, 24, 12));
      expect(bounds.from, DateTime(2026, 11));
      expect(bounds.until, DateTime(2026, 12));
      expect(bounds.days, 30);
      expect(namedMonth(bounds.from), DateTime(2026, 11));
    });
  });

  group('months from payday', () {
    setUp(() => monthStart = MonthStart.payday);

    test('run from the 25th to the 24th', () {
      final before = monthBounds(DateTime(2026, 11, 24, 23, 59));
      expect(before.from, DateTime(2026, 10, 25));
      expect(before.until, DateTime(2026, 11, 25));
      expect(before.days, 31);

      final payday = monthBounds(DateTime(2026, 11, 25));
      expect(payday.from, DateTime(2026, 11, 25));
      expect(payday.until, DateTime(2026, 12, 25));
    });

    test('cross into a new year, and are as long as their days', () {
      final january = monthBounds(DateTime(2027, 1, 10));
      expect(january.from, DateTime(2026, 12, 25));
      expect(january.until, DateTime(2027, 1, 25));
      expect(monthBounds(DateTime(2027, 3, 1)).days, 28);
    });

    test('a calendar still gets calendar months', () {
      final bounds = monthBounds(
        DateTime(2026, 11, 24),
        start: MonthStart.first,
      );
      expect(bounds.from, DateTime(2026, 11));
    });

    test('are named by the month most of their days are in', () {
      expect(namedMonth(DateTime(2026, 10, 25)), DateTime(2026, 11));
      expect(namedMonth(DateTime(2026, 12, 25)), DateTime(2027));
    });

    test('step a month at a time from their first day', () {
      expect(shiftMonths(DateTime(2026, 10, 25), 1), DateTime(2026, 11, 25));
      expect(shiftMonths(DateTime(2026, 1, 25), -2), DateTime(2025, 11, 25));
    });

    test('count their days from the 25th', () {
      final from = DateTime(2026, 10, 25);
      expect(dayOfMonth(from, DateTime(2026, 10, 25, 8)), 1);
      expect(dayOfMonth(from, DateTime(2026, 11, 24, 20)), 31);
    });

    test('account periods follow them', () {
      final now = DateTime(2026, 11, 10);
      expect(AccountPeriod.thisMonth.from(now), DateTime(2026, 10, 25));
      expect(AccountPeriod.lastMonth.from(now), DateTime(2026, 9, 25));
      expect(AccountPeriod.lastMonth.until(now), DateTime(2026, 10, 25));
      expect(
        AccountPeriod.thisMonth.contains(DateTime(2026, 10, 26), now),
        isTrue,
      );
      expect(
        AccountPeriod.thisMonth.contains(DateTime(2026, 10, 24), now),
        isFalse,
      );
    });
  });

  test('days read as spans', () {
    expect(daySpan(DateTime(2026, 11), DateTime(2026, 11, 14)), '1 – 14 Nov');
    expect(
      daySpan(DateTime(2026, 10, 25), DateTime(2026, 11, 24)),
      '25 Oct – 24 Nov',
    );
    expect(
      daySpan(DateTime(2026, 12, 25), DateTime(2027, 1, 24)),
      '25 Dec 2026 – 24 Jan 2027',
    );
    expect(daySpan(DateTime(2026, 11), DateTime(2026, 11)), '1 Nov');
  });

  group('the setting', () {
    test('is remembered, and applies straight away', () async {
      final store = MemoryMonthStartStore();
      final setting = MonthStartSetting(store: store);
      var told = 0;
      setting.addListener(() => told++);

      await setting.set(MonthStart.payday);
      expect(monthStart, MonthStart.payday);
      expect(told, 1);
      expect(await store.read(), 'payday');

      monthStart = MonthStart.first;
      await MonthStartSetting(store: store).load();
      expect(monthStart, MonthStart.payday);
    });

    test('something unknown saved leaves the 1st', () async {
      final store = MemoryMonthStartStore();
      await store.write('someday');
      await MonthStartSetting(store: store).load();
      expect(monthStart, MonthStart.first);
    });
  });

  group('Insights from payday', () {
    late TestDatabase database;
    late Ledger ledger;
    // Midday on 24 Nov 2026, the month's last day.
    final now = DateTime(2026, 11, 24, 12);
    var key = 0;

    setUp(() {
      monthStart = MonthStart.payday;
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now.toUtc());
      final wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        openingBalanceMinor: 500000,
        openedAt: DateTime(2026, 9, 1),
      );
      void spend(int amount, DateTime at) => ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: amount,
        feeMinor: 0,
        categoryId: 'category:food',
        counterpartyName: 'Payee',
        idempotencyKey: 'pay:${key++}',
        occurredAt: at,
      );
      // The day before payday counts in the month before.
      spend(30000, DateTime(2026, 10, 24, 18));
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 850000,
        idempotencyKey: 'salary:nov',
        occurredAt: DateTime(2026, 10, 25, 9),
      );
      spend(12500, DateTime(2026, 10, 26));
      spend(2000, DateTime(2026, 11, 20));
    });

    tearDown(() => database.dispose());

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRangaTheme(),
          home: InsightsScreen(
            ledger: ledger,
            privacyStore: FakePrivacyStore(),
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the month is its days, from payday to today', (tester) async {
      await pump(tester);

      expect(find.text('25 Oct – 24 Nov'), findsOneWidget);
      expect(find.text('NET SO FAR'), findsOneWidget);
      expect(
        find.text('RWF 850,000 in · RWF 14,500 out · Last day'),
        findsOneWidget,
      );
    });

    testWidgets('the month before ends the day before payday', (tester) async {
      await pump(tester);

      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();

      expect(find.text('25 Sep – 24 Oct'), findsOneWidget);
      expect(find.text('NET, 25 SEP – 24 OCT'), findsOneWidget);
      expect(find.text('RWF 0 in · RWF 30,000 out'), findsOneWidget);
    });

    testWidgets('the days fit a compact phone at large text', (tester) async {
      for (final scale in [1.0, 2.0]) {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildRangaTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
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
        expect(tester.takeException(), isNull);
        expect(find.text('25 Oct – 24 Nov'), findsOneWidget);
      }
    });

    test('Trends names each month by the one it ends in', () {
      final trends = loadTrends(
        ledger: ledger,
        now: now,
        currency: 'RWF',
        firstTransactionAt: ledger.firstTransactionAt(),
      );
      final months = [for (final month in trends.months) month.month];
      expect(months.last, DateTime(2026, 10, 25));
      expect(namedMonth(months.last), DateTime(2026, 11));
      expect(trends.months.last.moneyOut, 14500);
    });
  });
}
