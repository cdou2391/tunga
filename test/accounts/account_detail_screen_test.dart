import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/accounts/account_detail_screen.dart';
import 'package:ranga/accounts/account_period.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

final DateTime _now = DateTime(2026, 11, 20, 12);

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String accountId;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    accountId = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Test Bank',
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 11, 2),
    );
  });

  tearDown(() => database.dispose());

  Future<void> pumpDetail(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AccountDetailScreen(
          ledger: ledger,
          accountId: accountId,
          now: () => _now,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void spend(int amount, DateTime when, String key) => ledger.recordExpense(
    accountId: accountId,
    amountMinor: amount,
    occurredAt: when,
    idempotencyKey: key,
  );

  void earn(int amount, DateTime when, String key) => ledger.recordIncome(
    accountId: accountId,
    amountMinor: amount,
    occurredAt: when,
    idempotencyKey: key,
  );

  group('money in and out', () {
    testWidgets('leave out the opening balance and adjustments', (
      tester,
    ) async {
      ledger.recordAdjustment(
        accountId: accountId,
        deltaMinor: -3000,
        occurredAt: DateTime(2026, 11, 3),
        idempotencyKey: 'adjust',
      );
      await pumpDetail(tester);

      expect(find.text('RWF 0'), findsNWidgets(2));
    });

    testWidgets('use recorded activity and change with the period', (
      tester,
    ) async {
      earn(80000, DateTime(2026, 11, 5), 'a');
      spend(17000, DateTime(2026, 11, 6), 'b');
      spend(5000, DateTime(2026, 10, 6), 'c');
      earn(1000, DateTime(2026, 9, 6), 'd');
      spend(900, DateTime(2026, 6, 6), 'e');
      await pumpDetail(tester);

      expect(find.textContaining('this month'), findsNWidgets(2));
      expect(find.text('RWF 80,000'), findsOneWidget);
      expect(find.text('RWF 17,000'), findsOneWidget);

      await tester.tap(find.text('Last month'));
      await tester.pumpAndSettle();
      expect(find.text('RWF 0'), findsOneWidget);
      expect(find.text('RWF 5,000'), findsOneWidget);

      await tester.ensureVisible(find.text('All time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All time'));
      await tester.pumpAndSettle();
      expect(find.text('RWF 81,000'), findsOneWidget);
      expect(find.text('RWF 22,900'), findsOneWidget);
    });
  });

  group('AccountPeriod', () {
    final jan = DateTime(2027, 1, 15);

    test('this month starts on the first', () {
      expect(AccountPeriod.thisMonth.contains(DateTime(2027, 1), jan), isTrue);
      expect(
        AccountPeriod.thisMonth.contains(DateTime(2026, 12, 31, 23), jan),
        isFalse,
      );
    });

    test('last month crosses a year correctly', () {
      expect(
        AccountPeriod.lastMonth.contains(DateTime(2026, 12, 1), jan),
        isTrue,
      );
      expect(AccountPeriod.lastMonth.contains(DateTime(2027, 1), jan), isFalse);
      expect(
        AccountPeriod.lastMonth.contains(DateTime(2026, 11, 30), jan),
        isFalse,
      );
    });

    test('last 3 months covers this month and the two before it', () {
      expect(
        AccountPeriod.lastThreeMonths.contains(DateTime(2026, 11), jan),
        isTrue,
      );
      expect(
        AccountPeriod.lastThreeMonths.contains(DateTime(2026, 10, 31), jan),
        isFalse,
      );
    });

    test('all time includes everything', () {
      expect(AccountPeriod.allTime.contains(DateTime(2000), jan), isTrue);
    });
  });

  group('actions', () {
    testWidgets('coming-soon tiles say so and change nothing', (tester) async {
      await pumpDetail(tester);

      expect(find.text('Coming soon'), findsNWidgets(2));
      final before = ledger.activityOf(accountId).length;

      await tester.tap(find.text('Add transaction'));
      await tester.pump();
      expect(
        find.text('Adding a transaction is coming in a later update.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Transfer'));
      await tester.pump();
      expect(
        find.text('Transferring money is coming in a later update.'),
        findsOneWidget,
      );

      expect(ledger.activityOf(accountId), hasLength(before));
    });

    testWidgets('edit opens the edit form', (tester) async {
      await pumpDetail(tester);

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.text('Edit account'), findsOneWidget);
    });

    testWidgets('adjust and archive stay available in the menu', (
      tester,
    ) async {
      await pumpDetail(tester);

      expect(find.text('Adjust balance'), findsNothing);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adjust balance'));
      await tester.pumpAndSettle();
      expect(find.text('Actual balance'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive account'));
      await tester.pumpAndSettle();
      expect(find.text('Archive this account?'), findsOneWidget);
    });

    testWidgets('an archived account offers only edit and unarchive', (
      tester,
    ) async {
      ledger.archiveAccount(accountId);
      await pumpDetail(tester);

      expect(find.text('Add transaction'), findsNothing);
      expect(find.text('Transfer'), findsNothing);
      expect(find.byTooltip('More actions'), findsNothing);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Unarchive account'), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('labels the balance as tracked on the green card', (
      tester,
    ) async {
      await pumpDetail(tester);

      expect(find.text('Tracked balance'), findsOneWidget);
      expect(find.text('Test Bank'), findsOneWidget);
      expect(find.text('Recent activity'), findsOneWidget);
    });

    testWidgets('fits a compact phone', (tester) async {
      earn(80000, DateTime(2026, 11, 5), 'a');
      await pumpDetail(tester);

      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a compact phone at large text', (tester) async {
      earn(80000, DateTime(2026, 11, 5), 'a');
      await pumpDetail(tester, textScale: 2);

      expect(tester.takeException(), isNull);
    });

    testWidgets('action tiles share a row, then stack at large text', (
      tester,
    ) async {
      await pumpDetail(tester);
      expect(
        tester.getTopLeft(find.text('Add transaction')).dx,
        lessThan(tester.getTopLeft(find.text('Edit')).dx),
      );

      await pumpDetail(tester, textScale: 2);
      // Tall enough that the list builds every tile.
      tester.view.physicalSize = const Size(360, 2400);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.text('Transfer')).dy,
        lessThan(tester.getCenter(find.text('Edit')).dy),
      );
    });

    testWidgets('fits very large amounts', (tester) async {
      earn(999999999999, DateTime(2026, 11, 5), 'a');
      await pumpDetail(tester);

      expect(tester.takeException(), isNull);
    });
  });
}
