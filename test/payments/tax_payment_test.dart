import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/categories/category_keys.dart';
import 'package:tunga/contacts/contact_picker.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/message_capture.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/mtn_messages.dart';
import 'package:tunga/payments/rails/ussd_profiles.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

/// Made up, in the format of MTN's text after paying RRA.
String taxMessage({
  int amount = 50000,
  int fee = 1500,
  String id = '30000000101',
  String at = '2026-11-05 19:44:43',
  String payee = 'Rwanda Revenue',
}) =>
    '*162*TxId:$id*S*Your payment of $amount RWF to $payee with token  and '
    'ET Id: FTTEST0000000001 was completed at $at. Fee $fee RWF. Balance: '
    '40000 RWF . Message: - Approved or completed successfully. *EN#';

class _Dialer implements UssdDialer {
  final List<String> opened = [];

  @override
  Future<bool> open(String code) async {
    opened.add(code);
    return true;
  }
}

class _NoContacts implements ContactPicker {
  @override
  Future<PickedContact?> pick() async => null;
}

void main() {
  group('reading MTN\'s text', () {
    test('a payment to Rwanda Revenue is a tax, with its fee', () {
      final facts = readMtnMessage(taxMessage())!;

      expect(facts.isTax, isTrue);
      expect(facts.amountMinor, 50000);
      expect(facts.feeMinor, 1500);
      expect(facts.recipientName, 'Rwanda Revenue');
      expect(facts.providerReference, 'mtn-30000000101');

      final movement = readMoneyMovement(taxMessage())!;
      expect(movement.isTax, isTrue);
      expect(movement.isUtility, isFalse);
      expect(movement.fee, 1500);
    });

    test('another bill isn\'t', () {
      expect(readMtnMessage(taxMessage(payee: 'WASAC')), isNull);
      expect(readMoneyMovement(taxMessage(payee: 'WASAC'))!.isTax, isFalse);
    });
  });

  group('the code', () {
    test('MoMo dials the Doc ID, with no amount and no known fee', () {
      expect(
        mtnMoMoProfile.codeFor(
          kind: DestinationKind.tax,
          identifier: '1234567890',
          amount: 50000,
        ),
        '*182*3*6*1234567890#',
      );
      expect(
        mtnMoMoProfile.feeFor(
          kind: DestinationKind.tax,
          identifier: '1234567890',
          amount: 50000,
        ),
        isNull,
      );
    });

    test('only digits are dialled, and only from MoMo', () {
      expect(
        mtnMoMoProfile.codeFor(
          kind: DestinationKind.tax,
          identifier: '12345#99',
          amount: 50000,
        ),
        isNull,
      );
      expect(
        airtelMoneyProfile.codeFor(
          kind: DestinationKind.tax,
          identifier: '1234567890',
          amount: 50000,
        ),
        isNull,
      );
    });
  });

  group('paying a tax', () {
    late TestDatabase database;
    late Ledger ledger;
    late String wallet;
    late PaymentOrchestrator payments;
    late _Dialer dialer;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => DateTime(2030));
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
        RailRegistry([UssdRail(dialer = _Dialer())]),
        now: () => DateTime.parse('2026-11-05T19:40:00+02:00'),
      );
    });

    tearDown(() => database.dispose());

    PaymentRequest request({int amount = 50000}) => PaymentRequest(
      sourceAccountId: wallet,
      destinationKind: DestinationKind.tax,
      destinationIdentifier: '1234567890',
      amountMinor: amount,
      recipientName: 'Rwanda Revenue',
      categoryId: taxesCategoryId,
    );

    Future<PaymentIntent> payTax({int amount = 50000}) async {
      final intent = payments.create(
        request(amount: amount),
        clientKey: 'tax-$amount',
      );
      return payments.send(intent.id);
    }

    ActivityItem posted(String intentId) => ledger.activities().singleWhere(
      (item) =>
          item.type == TransactionType.payment &&
          item.description == null &&
          item.counterpartyName == 'Rwanda Revenue',
    );

    test('the review says only what\'s dialled', () {
      final preview = payments.preview(request());

      expect(preview.action, '*182*3*6*1234567890#');
      expect(preview.feeMinor, isNull);
      expect(preview.words.beforeConfirm, 'Your phone will dial {code}.');
      expect(
        payments.wordsFor(payments.create(request(), clientKey: 'w').id).finish,
        contains('PIN again'),
      );
    });

    test('MTN\'s text confirms it, in Taxes, with its fee', () async {
      final intent = await payTax();
      expect(dialer.opened, ['*182*3*6*1234567890#']);

      expect(payments.receiveMessage(taxMessage()), MessageResult.applied);

      final paid = payments.get(intent.id);
      expect(paid.status, PaymentStatus.confirmedByMessage);
      expect(paid.knownFeeMinor, 1500);
      expect(ledger.balanceOf(wallet), 100000 - 51500);
      final item = posted(intent.id);
      expect(item.categoryName, 'Taxes');
      expect(item.isTax, isTrue);
      expect(item.counterpartyIdentifier, '1234567890');
    });

    test('RRA\'s amount counts when it isn\'t the one typed', () async {
      final intent = await payTax();

      expect(
        payments.receiveMessage(taxMessage(amount: 48500)),
        MessageResult.applied,
      );

      expect(payments.get(intent.id).amountMinor, 48500);
      expect(ledger.balanceOf(wallet), 100000 - 48500 - 1500);
    });

    test('already marked as gone, a different amount is put right', () async {
      final intent = await payTax();
      payments.reportCompleted(intent.id);
      expect(ledger.balanceOf(wallet), 50000);

      payments.receiveMessage(taxMessage(amount: 48500));

      expect(ledger.balanceOf(wallet), 100000 - 48500 - 1500);
      expect(payments.get(intent.id).amountMinor, 48500);
      // Taxes counts what was paid, correction included.
      final spent = database.db.select(
        'SELECT SUM(e.amount_minor) AS spent FROM ledger_entries e '
        'JOIN categories c ON c.ledger_account_id = e.ledger_account_id '
        'WHERE c.id = ?',
        [taxesCategoryId],
      ).single['spent'];
      expect(spent, 48500);
      // The same text again changes nothing.
      expect(
        payments.receiveMessage(taxMessage(amount: 48500)),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(wallet), 100000 - 48500 - 1500);
    });

    test('a merchant\'s payment isn\'t taken for a tax', () async {
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.merchantCode,
          destinationIdentifier: '1234567',
          amountMinor: 50000,
        ),
        clientKey: 'shop',
      );
      await payments.send(intent.id);

      expect(
        payments.receiveMessage(taxMessage()),
        isNot(MessageResult.applied),
      );
      expect(payments.get(intent.id).status.isPosted, isFalse);
    });

    test('two waiting, the one for the amount paid is it', () async {
      final first = await payTax();
      final second = await payTax(amount: 20000);

      payments.receiveMessage(taxMessage(amount: 20000));

      expect(payments.get(second.id).status.isPosted, isTrue);
      expect(payments.get(first.id).status.isPosted, isFalse);
    });

    test('paid outside tunga, the text goes in Taxes', () {
      // Opened before the text, so it can be recorded.
      final other = TestDatabase();
      addTearDown(other.dispose);
      final ledger = Ledger(
        other.db,
        now: () => DateTime.parse('2026-11-01T00:00:00+02:00'),
      );
      ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 100000,
      );

      final result = MessageCapture(ledger)
          .record(readMoneyMovement(taxMessage())!);

      expect(result, CaptureResult.recorded);
      final item = ledger.activities().singleWhere(
        (item) => item.counterpartyName == 'Rwanda Revenue',
      );
      expect(item.categoryId, taxesCategoryId);
      expect(item.isTax, isFalse);
    });

    test('a Doc ID is never saved as a beneficiary', () {
      expect(
        () => ledger.beneficiaries.add(
          name: 'RRA',
          partyType: PartyType.business,
          kind: DestinationKind.tax,
          provider: 'MTN MoMo',
          identifier: '1234567890',
        ),
        throwsA(isA<BeneficiaryException>()),
      );
    });

    test('a tax paid isn\'t offered to save', () async {
      final intent = await payTax();
      payments.receiveMessage(taxMessage());

      expect(ledger.beneficiaries.toSave(posted(intent.id).id), isNull);
    });
  });

  group('the Taxes category', () {
    late Directory directory;
    late String path;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('tunga_taxes_');
      path = p.join(directory.path, 'tunga.db');
    });

    tearDown(() => directory.deleteSync(recursive: true));

    Database open({int? version}) => openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: version == null
          ? appMigrations
          : appMigrations.take(version).toList(),
    );

    test('is added on upgrading', () {
      open(version: 40).close();

      final upgraded = open();
      addTearDown(upgraded.close);

      final taxes = Ledger(upgraded).category(taxesCategoryId);
      expect(taxes.name, 'Taxes');
      expect(taxes.iconKey, 'taxes');
    });

    test('one of the person\'s own is used instead', () {
      final old = open(version: 40);
      final own = Ledger(old)
          .createCategory(name: 'taxes', kind: LedgerAccountKind.expense);
      old.close();

      final upgraded = open();
      addTearDown(upgraded.close);
      final ledger = Ledger(upgraded);

      final named = ledger
          .categories(LedgerAccountKind.expense)
          .where((c) => isTaxesCategory(c.id, c.name));
      expect(named.map((c) => c.id), [own]);
    });
  });

  group('on the Pay screen', () {
    late TestDatabase database;
    late Ledger ledger;
    late PaymentOrchestrator payments;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
      payments = PaymentOrchestrator(
        database.db,
        ledger,
        RailRegistry([UssdRail(_Dialer())]),
      );
    });

    tearDown(() => database.dispose());

    String addWallet(String provider) => ledger.createAccount(
      name: provider,
      type: TrackedAccountType.mobileWallet,
      institution: provider,
      fundingProvider: provider,
      openingBalanceMinor: 100000,
    );

    Future<void> pumpPay(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: SendMoneyScreen(
            ledger: ledger,
            payments: payments,
            contacts: _NoContacts(),
            isPaying: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, String keys) async {
      for (final key in keys.split('')) {
        await tester.tap(find.byKey(ValueKey('keypad-$key')));
        await tester.pump();
      }
    }

    testWidgets('a Doc ID and amount open the review, in Taxes', (
      tester,
    ) async {
      addWallet('MTN MoMo');
      await pumpPay(tester);

      await tester.tap(find.text('Tax (RRA)'));
      await tester.pumpAndSettle();
      expect(find.text('RRA DOC ID'), findsOneWidget);
      expect(find.byTooltip('Saved beneficiaries'), findsNothing);
      expect(find.byTooltip('Contacts'), findsNothing);

      await press(tester, '1234567890');
      expect(find.text('Rwanda Revenue · MoMo'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('keypad-next')));
      await tester.pumpAndSettle();
      await press(tester, '50000');
      await tester.tap(find.byKey(const ValueKey('keypad-next')));
      await tester.pumpAndSettle();

      expect(find.text('Review payment'), findsOneWidget);
      expect(find.text('Rwanda Revenue'), findsOneWidget);
      expect(find.text('Tax · Doc ID 1234567890'), findsOneWidget);
      expect(
        find.textContaining('*182*3*6*1234567890#', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Taxes'), findsOneWidget);
    });

    testWidgets('no Doc ID asks for one', (tester) async {
      addWallet('MTN MoMo');
      await pumpPay(tester);

      await tester.tap(find.text('Tax (RRA)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('keypad-next')));
      await tester.pumpAndSettle();

      expect(
        find.text('Enter the RRA Doc ID, using digits only.'),
        findsOneWidget,
      );
    });

    testWidgets('Airtel Money can\'t pay a tax', (tester) async {
      addWallet('Airtel Money');
      await pumpPay(tester);

      expect(find.text('Merchant'), findsOneWidget);
      expect(find.text('Tax (RRA)'), findsNothing);
    });
  });
}
