import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_form_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/transaction_detail_screen.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

// Made up, in the format of MTN's real texts.
const String _paidShop =
    'TxId:50000000002*S*Your payment of 4,800 RWF to TEST SUPERMARKET 1234567 '
    'was completed at 2026-12-24 15:37:47.  Balance: 95,200 RWF. Fee 0 RWF.*EN#.';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late PaymentOrchestrator payments;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => DateTime(2026, 12, 1));
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer())]),
    );
  });

  tearDown(() => database.dispose());

  String paidShop() {
    payments.receiveMessage(_paidShop);
    return ledger
        .activities()
        .firstWhere((item) => item.counterpartyIdentifier != null)
        .id;
  }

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

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('a merchant from a text is saved with its name and code', (
    tester,
  ) async {
    final id = paidShop();
    await open(tester, id);

    expect(find.text('Pay TEST SUPERMARKET in one tap next time'), findsOne);
    await tap(tester, find.text('Save as beneficiary'));

    expect(find.byType(BeneficiaryFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'TEST SUPERMARKET'), findsOne);
    expect(find.widgetWithText(TextFormField, '1234567'), findsOne);
    await tap(tester, find.widgetWithText(FilledButton, 'Add beneficiary'));

    final saved = ledger.beneficiaries.active().single;
    expect(saved.kind, DestinationKind.merchantCode);
    expect(saved.identifier, '1234567');
    expect(ledger.transaction(id).beneficiaryId, saved.id);
    // Back on the payment, it's saved, so it isn't offered again.
    expect(find.text('Save as beneficiary'), findsNothing);
  });

  testWidgets('a code saved already isn\'t offered', (tester) async {
    ledger.beneficiaries.add(
      name: 'Corner Shop',
      partyType: PartyType.business,
      kind: DestinationKind.merchantCode,
      provider: 'MTN MoMo',
      identifier: '01234567',
    );
    await open(tester, paidShop());

    expect(find.text('Save as beneficiary'), findsNothing);
  });

  test('a bank account paid through eKash is offered as one', () async {
    final intent = payments.create(
      PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.bankAccount,
        destinationIdentifier: '4012345678',
        amountMinor: 1000,
        destinationProvider: 'I&M Bank',
      ),
      clientKey: 'bank',
    );
    database.db.execute(
      "UPDATE payment_intents SET status = 'SUBMITTED' WHERE id = ?",
      [intent.id],
    );
    payments.reportCompleted(intent.id);
    final id = ledger
        .activities()
        .firstWhere((item) => item.counterpartyIdentifier == '4012345678')
        .id;

    final toSave = ledger.beneficiaries.toSave(id)!;
    expect(toSave.kind, DestinationKind.bankAccount);
    expect(toSave.identifier, '4012345678');
  });

  test('money received from a masked number isn\'t offered', () {
    payments.receiveMessage(
      'You have received 5000 RWF from SOME ONE (*********111) at '
      '2026-12-24 10:00:00. Balance:105000 RWF. FT Id: 30000000002.',
    );
    for (final item in ledger.activities()) {
      expect(ledger.beneficiaries.toSave(item.id), isNull);
    }
  });
}
