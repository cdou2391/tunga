import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/insights/money_figures.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/payments/rails/ussd_rail.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/transactions/activities_screen.dart';
import 'package:ranga/transactions/activity_summary.dart';

import '../support/test_database.dart';

class _FakeDialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String bank;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'BK',
      openingBalanceMinor: 100000,
    );
  });

  tearDown(() => database.dispose());

  group('totals', () {
    test('count money in and out, and not opening balances', () {
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 8000,
        idempotencyKey: 'in',
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 3000,
        feeMinor: 100,
        counterpartyName: 'Annette',
        idempotencyKey: 'out',
      );

      final flow = MoneyFigures.of(ledger.activities(), ledger.moneyLinks());

      expect((flow.received['RWF'] ?? 0), 8000);
      expect((flow.spent['RWF'] ?? 0), 3100);
    });

    test('a transfer counts for one account, not across all of them', () {
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 2000,
        idempotencyKey: 'transfer',
      );

      final links = ledger.moneyLinks();
      expect(MoneyFigures.of(ledger.activities(), links).isEmpty, isTrue);
      expect(
        MoneyFigures.of(
          ledger.activities(),
          links,
          accountId: wallet,
        ).received['RWF'],
        2000,
      );
      expect(
        MoneyFigures.of(
          ledger.activities(),
          links,
          accountId: bank,
        ).spent['RWF'],
        2000,
      );
    });

    test('a reversal undoes what it corrects', () {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 3000,
        counterpartyName: 'Annette',
        idempotencyKey: 'out',
      );
      ledger.reverse(transactionId: id, idempotencyKey: 'reverse');

      final flow = MoneyFigures.of(ledger.activities(), ledger.moneyLinks());

      expect((flow.spent['RWF'] ?? 0), 0);
      expect((flow.received['RWF'] ?? 0), 0);
    });

    test('currencies stay apart', () {
      final dollars = ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.bank,
        institution: 'BK',
        currency: 'USD',
        openingBalanceMinor: 0,
      );
      ledger.recordIncome(
        accountId: dollars,
        amountMinor: 500,
        idempotencyKey: 'usd',
      );
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 700,
        idempotencyKey: 'rwf',
      );

      final summary = MoneyFigures.of(ledger.activities(), ledger.moneyLinks());

      expect(summary.received['USD'], 500);
      expect(summary.received['RWF'], 700);
    });
  });

  group('when something happened', () {
    final now = DateTime(2026, 11, 5, 15);

    test('falls into today, yesterday, or earlier', () {
      expect(
        ActivityDay.of(DateTime(2026, 11, 5, 0, 1), now),
        ActivityDay.today,
      );
      expect(
        ActivityDay.of(DateTime(2026, 11, 4, 23, 59), now),
        ActivityDay.yesterday,
      );
      expect(ActivityDay.of(DateTime(2026, 11, 3), now), ActivityDay.earlier);
    });

    test('works across the start of a month', () {
      expect(
        ActivityDay.of(DateTime(2026, 10, 31), DateTime(2026, 11, 1, 9)),
        ActivityDay.yesterday,
      );
    });

    test('shows the time today, and the date otherwise', () {
      expect(formatActivityWhen(DateTime(2026, 11, 5, 9, 7), now), '09:07');
      expect(formatActivityWhen(DateTime(2026, 11, 4, 9), now), '4 Nov');
      expect(formatActivityWhen(DateTime(2025, 12, 4, 9), now), '4 Dec 2025');
    });
  });

  group('the list', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildRangaTheme(), home: screen),
      );
      await tester.pumpAndSettle();
    }

    PaymentOrchestrator orchestrator() => PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_FakeDialer())]),
    );

    Future<void> startPayment(
      WidgetTester tester,
      PaymentOrchestrator payments,
    ) async {
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: '250788123456',
          recipientName: 'Annette',
          amountMinor: 5000,
        ),
        clientKey: 'waiting',
      );
      await tester.runAsync(() => payments.send(intent.id));
    }

    testWidgets('a waiting payment shows, and doesn\'t count in the totals', (
      tester,
    ) async {
      final payments = orchestrator();
      await startPayment(tester, payments);
      await pump(tester, ActivitiesScreen(ledger: ledger, payments: payments));

      expect(find.text('Waiting for your answer'), findsOneWidget);
      expect(find.text('Annette'), findsOneWidget);
      expect(find.text('−RWF 5,100'), findsOneWidget);
      expect(find.text('RWF 5,000'), findsNothing);

      await tester.tap(find.text('Annette'));
      await tester.pumpAndSettle();

      expect(find.text('Did the payment go through?'), findsOneWidget);
    });

    testWidgets('a failed payment shows, moves no money, and can be fixed', (
      tester,
    ) async {
      final payments = orchestrator();
      await startPayment(tester, payments);
      payments.reportFailed(payments.waiting().single.id);
      await pump(tester, ActivitiesScreen(ledger: ledger, payments: payments));

      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Annette'), findsOneWidget);
      expect(find.text('RWF 5,000'), findsOneWidget);
      expect(find.text('−RWF 5,000'), findsNothing);
      expect(ledger.balanceOf(wallet), 100000);

      await tester.tap(find.text('Annette'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('It did go through'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record it'));
      await tester.pumpAndSettle();
      expect(ledger.balanceOf(wallet), 94900);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Failed'), findsNothing);
      expect(find.text('−RWF 5,100'), findsWidgets);
    });

    testWidgets('a cancelled payment shows, and follows the filters', (
      tester,
    ) async {
      final payments = orchestrator();
      await startPayment(tester, payments);
      payments.reportCancelled(payments.waiting().single.id);
      await pump(tester, ActivitiesScreen(ledger: ledger, payments: payments));

      expect(find.text('Cancelled'), findsOneWidget);

      await tester.ensureVisible(find.text('Income'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();

      expect(find.text('Cancelled'), findsNothing);
    });

    testWidgets('a waiting payment follows the filters', (tester) async {
      final payments = orchestrator();
      await startPayment(tester, payments);
      await pump(tester, ActivitiesScreen(ledger: ledger, payments: payments));

      await tester.ensureVisible(find.text('Income'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      expect(find.text('Annette'), findsNothing);

      await tester.ensureVisible(find.text('Payments'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payments'));
      await tester.pumpAndSettle();
      expect(find.text('Annette'), findsOneWidget);

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'nobody');
      await tester.pumpAndSettle();
      expect(find.text('Annette'), findsNothing);

      await tester.enterText(find.byType(TextField), 'anne');
      await tester.pumpAndSettle();
      expect(find.text('Annette'), findsOneWidget);
    });

    testWidgets('the status filter shows one kind of entry at a time', (
      tester,
    ) async {
      final payments = orchestrator();
      Future<String> start(String name) async {
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.phone,
            destinationIdentifier: '250788123456',
            recipientName: name,
            amountMinor: 5000,
          ),
          clientKey: name,
        );
        await tester.runAsync(() => payments.send(intent.id));
        return intent.id;
      }

      await start('Waiting One');
      payments.reportFailed(await start('Failed One'));
      payments.reportCancelled(await start('Cancelled One'));
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 200,
        counterpartyName: 'Posted One',
        idempotencyKey: 'posted',
      );
      await pump(tester, ActivitiesScreen(ledger: ledger, payments: payments));

      const names = [
        'Waiting One',
        'Failed One',
        'Cancelled One',
        'Posted One',
      ];
      void expectOnly(String shown) {
        for (final name in names) {
          expect(
            find.text(name),
            name == shown ? findsOneWidget : findsNothing,
            reason: name,
          );
        }
      }

      for (final name in names) {
        expect(find.text(name), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      Future<void> choose(String status) async {
        final chip = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(status),
        );
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      await choose('Completed');
      expectOnly('Posted One');
      await choose('Waiting');
      expectOnly('Waiting One');
      await choose('Failed');
      expectOnly('Failed One');
      await choose('Cancelled');
      expectOnly('Cancelled One');
      await choose('All');
      for (final name in names) {
        expect(find.text(name), findsOneWidget);
      }
    });

    testWidgets('a category adds to who was paid, but Uncategorized doesn\'t', (
      tester,
    ) async {
      final transport = ledger
          .categories(LedgerAccountKind.expense)
          .firstWhere((category) => category.name == 'Transport');
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 100,
        categoryId: transport.id,
        counterpartyName: 'Moto',
        idempotencyKey: 'categorized',
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 200,
        counterpartyName: 'Annette',
        idempotencyKey: 'plain',
      );
      await pump(tester, ActivitiesScreen(ledger: ledger));

      expect(find.text('Transport – Moto'), findsOneWidget);
      expect(find.text('Annette'), findsOneWidget);
    });
  });
}
