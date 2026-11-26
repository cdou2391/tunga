import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/transaction_detail_screen.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String received;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 1000,
    );
    received = ledger.recordFromMessage(
      toAccountId: wallet,
      feeAccountId: wallet,
      amountMinor: 50000,
      idempotencyKey: 'message:TEST1',
      counterpartyName: 'Test Sender',
      needsReview: true,
    );
  });

  tearDown(() => database.dispose());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: TransactionDetailScreen(ledger: ledger, transactionId: received),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('It\'s mine keeps it and stops asking', (tester) async {
    await pump(tester);
    expect(find.text('Is this yours?'), findsOneWidget);

    await tester.tap(find.text('It\'s mine'));
    await tester.pumpAndSettle();

    expect(find.text('Is this yours?'), findsNothing);
    expect(ledger.balanceOf(wallet), 51000);
  });

  testWidgets('Not mine reverses it', (tester) async {
    await pump(tester);

    await tester.tap(find.text('Not mine'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reverse it'));
    await tester.pumpAndSettle();

    expect(find.text('Is this yours?'), findsNothing);
    expect(ledger.balanceOf(wallet), 1000);
  });

  testWidgets('one typed in by hand never asks', (tester) async {
    received = ledger.recordIncome(
      accountId: wallet,
      amountMinor: 100,
      idempotencyKey: 'by-hand',
    );
    await pump(tester);

    expect(find.text('Is this yours?'), findsNothing);
  });
}
