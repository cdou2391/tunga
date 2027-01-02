import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activities_screen.dart';
import 'package:tunga/transactions/transaction_detail_screen.dart';

import '../support/test_database.dart';

// All names and numbers are made up.
void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  var count = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => DateTime(2026, 12, 20));
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      openingBalanceMinor: 1000000,
    );
  });

  tearDown(() => database.dispose());

  String pay(String? name, String? number, {int amount = 100}) =>
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: amount,
        counterpartyName: name,
        counterpartyIdentifier: number,
        occurredAt: DateTime(2026, 12, 10, 0, count),
        idempotencyKey: 'payment-${count++}',
      );

  Set<String> paidTo(String id) => {
    for (final item in ledger.activities(
      payee: Payee.of(ledger.activityItem(id)),
    ))
      item.id,
  };

  group('payments with the same payee', () {
    test('a number matches however it is written', () {
      final first = pay('Test Person', '0788000111');
      final second = pay('TEST PERSON', '250788000111');
      pay('Test Person', '0788000222');

      expect(paidTo(first), {first, second});
    });

    test('without a number, the name decides, ignoring case', () {
      final first = pay('Test Shop Ltd', null);
      final second = pay('TEST SHOP LTD', null);
      final withCode = pay('Test Shop Ltd', '123456');
      pay('Other Shop', null);

      expect(paidTo(first), {first, second, withCode});
      // A number doesn't take in another number's payments of the same name.
      expect(paidTo(withCode), {first, second, withCode});
      final otherCode = pay('Test Shop Ltd', '654321');
      expect(paidTo(withCode), {first, second, withCode});
      expect(paidTo(otherCode), {first, second, otherCode});
    });

    test('nothing to go by means no payee', () {
      expect(Payee.of(ledger.activityItem(pay(null, null))), isNull);
    });
  });

  group('Payment details', () {
    Future<void> open(WidgetTester tester, String id) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: TransactionDetailScreen(ledger: ledger, transactionId: id),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('tapping who it was paid to lists their payments', (
      tester,
    ) async {
      final id = pay('Test Shop Ltd', null, amount: 1500);
      pay('Test Shop Ltd', null, amount: 2700);
      pay('Other Shop', null, amount: 900);
      await open(tester, id);

      await tester.tap(find.text('Test Shop Ltd').last);
      await tester.pumpAndSettle();

      final screen = tester.widget<ActivitiesScreen>(
        find.byType(ActivitiesScreen),
      );
      expect(screen.title, 'Paid to Test Shop Ltd');
      expect(find.textContaining('1,500'), findsWidgets);
      expect(find.textContaining('2,700'), findsWidgets);
      expect(find.textContaining('900'), findsNothing);
    });

    testWidgets('a saved beneficiary lists all of theirs', (tester) async {
      final beneficiary = ledger.beneficiaries.add(
        name: 'Test Person',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788000111',
      );
      final id = pay('Test Person', '0788000111');
      ledger.beneficiaries.linkTransactions(beneficiary);
      await open(tester, id);

      await tester.tap(find.text('Test Person').last);
      await tester.pumpAndSettle();

      final screen = tester.widget<ActivitiesScreen>(
        find.byType(ActivitiesScreen),
      );
      expect(screen.beneficiaryId, beneficiary);
      expect(screen.payee, isNull);
    });

    testWidgets('with only a number, the number is the link', (tester) async {
      final id = pay(null, '0788000111');
      await open(tester, id);

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.hint == 'Shows every payment with them',
        ),
        findsOneWidget,
      );
    });
  });
}
