import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/accounts/account_detail_screen.dart';
import 'package:ranga/accounts/account_form_screen.dart';
import 'package:ranga/ledger/currency.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String card;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    card = ledger.createAccount(
      name: 'Card',
      type: TrackedAccountType.creditCard,
      institution: 'Test Bank',
      openingBalanceMinor: 150000,
      creditLimitMinor: 500000,
    );
  });

  tearDown(() => database.dispose());

  group('ledger', () {
    test('available credit is the limit less what is owed', () {
      final account = ledger.account(card);
      expect(account.creditLimitMinor, 500000);
      expect(account.availableCreditMinor, 350000);

      ledger.recordExpense(
        accountId: card,
        amountMinor: 400000,
        idempotencyKey: 'big',
      );
      expect(ledger.account(card).availableCreditMinor, -50000);
    });

    test('a limit can be changed and cleared', () {
      ledger.setCreditLimit(card, 800000);
      expect(ledger.account(card).availableCreditMinor, 650000);

      ledger.setCreditLimit(card, null);
      expect(ledger.account(card).creditLimitMinor, isNull);
      expect(ledger.account(card).availableCreditMinor, isNull);
    });

    test('only a credit card takes a positive limit', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.mobileWallet,
        openingBalanceMinor: 0,
      );
      Matcher fails = throwsA(
        isA<LedgerException>().having(
          (e) => e.code,
          'code',
          LedgerErrorCode.invalidCreditLimit,
        ),
      );
      expect(() => ledger.setCreditLimit(wallet, 1000), fails);
      expect(() => ledger.setCreditLimit(card, 0), fails);
      expect(
        () => ledger.createAccount(
          name: 'Bank',
          type: TrackedAccountType.bank,
          openingBalanceMinor: 0,
          creditLimitMinor: 1000,
        ),
        fails,
      );
    });
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: buildRangaTheme(), home: home));
    await tester.pumpAndSettle();
  }

  group('account details', () {
    testWidgets('shows what a credit card can still spend', (tester) async {
      await pump(tester, AccountDetailScreen(ledger: ledger, accountId: card));

      expect(
        find.text('${formatMoney(350000, 'RWF')} available'),
        findsOneWidget,
      );
      expect(find.text('of ${formatMoney(500000, 'RWF')}'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('says when the card is over its limit', (tester) async {
      ledger.recordExpense(
        accountId: card,
        amountMinor: 400000,
        idempotencyKey: 'big',
      );
      await pump(tester, AccountDetailScreen(ledger: ledger, accountId: card));

      expect(
        find.text('Over limit by ${formatMoney(50000, 'RWF')}'),
        findsOneWidget,
      );
    });

    testWidgets('shows nothing without a limit', (tester) async {
      ledger.setCreditLimit(card, null);
      await pump(tester, AccountDetailScreen(ledger: ledger, accountId: card));

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('available'), findsNothing);
    });
  });

  group('account form', () {
    testWidgets('asks for a limit only on a credit card', (tester) async {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        openingBalanceMinor: 0,
      );
      await pump(
        tester,
        AccountFormScreen(ledger: ledger, account: ledger.account(wallet)),
      );
      expect(find.text('Credit limit (optional)'), findsNothing);
    });

    testWidgets('edits a credit card limit', (tester) async {
      await pump(
        tester,
        AccountFormScreen(ledger: ledger, account: ledger.account(card)),
      );
      final field = find.widgetWithText(
        TextFormField,
        'Credit limit (optional)',
      );
      expect(field, findsOneWidget);

      await tester.enterText(field, '700000');
      await tester.ensureVisible(find.text('Save changes'));
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      expect(ledger.account(card).creditLimitMinor, 700000);
    });
  });
}
