import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/transactions/activities_screen.dart';

import '../support/test_database.dart';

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
      openingBalanceMinor: 100000,
    );
    bank = ledger.createAccount(
      name: 'BK',
      type: TrackedAccountType.bank,
      institution: 'Bank of Kigali',
      openingBalanceMinor: 100000,
    );
  });

  tearDown(() => database.dispose());

  String pay(String name, {int fee = 0, int amount = 5000}) =>
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: amount,
        idempotencyKey: name,
        counterpartyName: name,
        feeMinor: fee,
      );

  group('the ledger', () {
    test('finds fees inside payments and fees on their own', () {
      pay('With fee', fee: 100);
      pay('No fee');
      final late = ledger.recordLateFee(
        accountId: wallet,
        amountMinor: 50,
        idempotencyKey: 'late',
        relatedTransactionId: pay('Base'),
      );

      final found = ledger.activities(withFeeOnly: true).map((i) => i.id);

      expect(found, hasLength(2));
      expect(found, contains(late));
    });

    test('leaves out income, transfers and opening balances with no fee', () {
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'income',
      );
      ledger.recordTransfer(
        fromAccountId: wallet,
        toAccountId: bank,
        amountMinor: 100,
        idempotencyKey: 'transfer',
      );

      expect(ledger.activities(withFeeOnly: true), isEmpty);
    });

    test('finds a fee on a transfer from a message', () {
      ledger.recordFromMessage(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 10000,
        feeAccountId: bank,
        feeMinor: 20,
        idempotencyKey: 'moved',
      );

      expect(ledger.activities(withFeeOnly: true), hasLength(1));
    });

    test('for one account, only fees paid from that account', () {
      ledger.recordFromMessage(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 10000,
        feeAccountId: bank,
        feeMinor: 20,
        idempotencyKey: 'moved',
      );

      expect(
        ledger.activities(withFeeOnly: true, accountId: bank),
        hasLength(1),
      );
      expect(ledger.activities(withFeeOnly: true, accountId: wallet), isEmpty);
    });

    test('a reversed payment\'s fee is gone', () {
      final payment = pay('With fee', fee: 100);

      ledger.reverse(transactionId: payment, idempotencyKey: 'undo');

      expect(ledger.activities(withFeeOnly: true), isEmpty);
    });
  });

  group('the Fees pill', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildRangaTheme(), home: screen),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapFees(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Fees'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fees'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows only what had a fee, at the fee\'s amount', (
      tester,
    ) async {
      pay('With fee', fee: 100);
      pay('No fee');
      await pump(tester, ActivitiesScreen(ledger: ledger));
      expect(find.text('- RWF 5,100'), findsOneWidget);
      expect(find.text('No fee'), findsOneWidget);

      await tapFees(tester);

      expect(find.text('With fee'), findsOneWidget);
      expect(find.text('- RWF 100'), findsOneWidget);
      expect(find.text('- RWF 5,100'), findsNothing);
      expect(find.text('No fee'), findsNothing);
    });

    testWidgets('a fee on its own shows at its amount', (tester) async {
      ledger.recordLateFee(
        accountId: wallet,
        amountMinor: 50,
        idempotencyKey: 'late',
        relatedTransactionId: pay('Base'),
      );
      await pump(tester, ActivitiesScreen(ledger: ledger));

      await tapFees(tester);

      expect(find.text('- RWF 50'), findsOneWidget);
    });

    testWidgets('a transfer shows its fee, not what moved', (tester) async {
      ledger.recordFromMessage(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 10000,
        feeAccountId: bank,
        feeMinor: 20,
        idempotencyKey: 'moved',
      );
      await pump(tester, ActivitiesScreen(ledger: ledger));

      await tapFees(tester);

      expect(find.text('- RWF 20'), findsOneWidget);
      expect(find.textContaining('10,000'), findsNothing);
    });

    testWidgets('tapping one opens the whole transaction', (tester) async {
      pay('With fee', fee: 100);
      await pump(tester, ActivitiesScreen(ledger: ledger));
      await tapFees(tester);

      await tester.tap(find.text('With fee'));
      await tester.pumpAndSettle();

      expect(find.textContaining('5,100'), findsWidgets);
    });

    testWidgets('another pill goes back to whole amounts', (tester) async {
      pay('With fee', fee: 100);
      await pump(tester, ActivitiesScreen(ledger: ledger));
      await tapFees(tester);

      await tester.ensureVisible(find.text('Payments'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Payments'));
      await tester.pumpAndSettle();

      expect(find.text('- RWF 5,100'), findsOneWidget);
    });
  });
}
