import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiaries_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_form_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/add_transaction_screen.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String add(String name, {String identifier = '0788123456'}) =>
      ledger.beneficiaries.add(
        name: name,
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: identifier,
      );

  Future<void> tapSave(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.widgetWithText(FilledButton, label));
    await tester.tap(find.widgetWithText(FilledButton, label));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  testWidgets('adds the first beneficiary', (tester) async {
    await pump(tester, BeneficiariesScreen(ledger: ledger));
    expect(find.text('No beneficiaries yet'), findsOneWidget);

    await tester.tap(find.text('Add your first beneficiary'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Annette');
    await tester.enterText(field('Phone number'), '0788 123 456');
    await tapSave(tester, 'Add beneficiary');

    expect(find.text('Annette'), findsOneWidget);
    expect(find.text('MTN MoMo · +250 788 123 456'), findsOneWidget);
  });

  testWidgets('saving says how many past transactions it linked', (
    tester,
  ) async {
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 1000,
    );
    // Made up.
    ledger.recordFromMessage(
      fromAccountId: wallet,
      feeAccountId: wallet,
      amountMinor: 500,
      idempotencyKey: 'message:1',
      counterpartyName: 'Test Person',
      counterpartyIdentifier: '250788123456',
    );
    await pump(tester, BeneficiariesScreen(ledger: ledger));

    await tester.tap(find.text('Add your first beneficiary'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Annette');
    await tester.enterText(field('Phone number'), '0788 123 456');
    await tapSave(tester, 'Add beneficiary');

    expect(find.text('1 transaction linked'), findsOneWidget);
  });

  group('a bank account', () {
    Future<void> openForm(WidgetTester tester) async {
      await pump(tester, BeneficiariesScreen(ledger: ledger));
      await tester.tap(find.text('Add your first beneficiary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank account').last);
      await tester.pumpAndSettle();
    }

    testWidgets('Provider lists the wallets and banks together', (
      tester,
    ) async {
      await pump(tester, BeneficiaryFormScreen(ledger: ledger));

      await tester.tap(find.text('Provider'));
      await tester.pumpAndSettle();

      expect(find.text('Airtel Money'), findsOneWidget);
      for (final name in ['Bank of Kigali', 'BPR Bank', 'Equity Bank']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
    });

    testWidgets('choosing a bank sets Pay to, and a wallet sets it back', (
      tester,
    ) async {
      await pump(tester, BeneficiaryFormScreen(ledger: ledger));
      expect(field('Phone number'), findsOneWidget);

      await tester.tap(find.text('Provider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BPR Bank').last);
      await tester.pumpAndSettle();
      expect(field('Account number'), findsOneWidget);
      expect(find.text('Bank account'), findsOneWidget);

      await tester.tap(find.text('Provider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MTN MoMo').last);
      await tester.pumpAndSettle();
      expect(field('Phone number'), findsOneWidget);
    });

    testWidgets('picks a bank from Provider, and saves', (tester) async {
      await openForm(tester);

      // Choosing Bank account can't stay on a wallet.
      expect(find.text('Bank of Kigali'), findsOneWidget);
      expect(find.text('MTN MoMo'), findsNothing);

      await tester.tap(find.text('Provider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equity Bank').last);
      await tester.pumpAndSettle();

      await tester.enterText(field('Name'), 'Annette');
      await tester.enterText(field('Account number'), '4012 345 678');
      await tapSave(tester, 'Add beneficiary');

      final saved = ledger.beneficiaries.active().single;
      expect(saved.kind, DestinationKind.bankAccount);
      expect(saved.provider, 'Equity Bank');
      expect(saved.identifier, '4012345678');
      expect(find.text('Equity Bank · 4012345678'), findsOneWidget);
    });

    testWidgets('the form rejects what can\'t be an account', (tester) async {
      await openForm(tester);
      await tester.enterText(field('Name'), 'Annette');
      await tester.enterText(field('Account number'), '12');
      await tapSave(tester, 'Add beneficiary');

      expect(
        find.text('Enter the account number, using digits only.'),
        findsOneWidget,
      );
      expect(ledger.beneficiaries.active(), isEmpty);
    });

    testWidgets('going back to a phone number offers the wallets', (
      tester,
    ) async {
      await openForm(tester);
      await tester.enterText(field('Account number'), '4012345678');

      await tester.tap(find.text('Pay to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Phone number').last);
      await tester.pumpAndSettle();

      expect(find.text('Provider'), findsOneWidget);
      expect(find.text('MTN MoMo'), findsOneWidget);
      // What was typed for the account doesn't carry over.
      expect(find.text('4012345678'), findsNothing);
    });
  });

  testWidgets('the form rejects an invalid number', (tester) async {
    await pump(tester, BeneficiariesScreen(ledger: ledger));
    await tester.tap(find.text('Add your first beneficiary'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Annette');
    await tester.enterText(field('Phone number'), '12345');
    await tapSave(tester, 'Add beneficiary');

    expect(find.textContaining('Rwandan mobile number'), findsOneWidget);
    expect(ledger.beneficiaries.active(), isEmpty);
  });

  testWidgets('asks before saving a number under the wrong provider', (
    tester,
  ) async {
    await pump(tester, BeneficiariesScreen(ledger: ledger));
    await tester.tap(find.text('Add your first beneficiary'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Annette');
    await tester.enterText(field('Phone number'), '0728 123 456');
    await tapSave(tester, 'Add beneficiary');

    expect(
      find.text('This number looks like Airtel Money, not MTN MoMo.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Go back'));
    await tester.pumpAndSettle();
    expect(ledger.beneficiaries.active(), isEmpty);

    await tapSave(tester, 'Add beneficiary');
    await tester.tap(find.text('Save anyway'));
    await tester.pumpAndSettle();
    expect(ledger.beneficiaries.active().single.provider, 'MTN MoMo');
  });

  testWidgets('asks before saving the same name twice', (tester) async {
    add('Annette');
    await pump(tester, BeneficiariesScreen(ledger: ledger));
    await tester.tap(find.byTooltip('Add beneficiary'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'annette');
    await tester.enterText(field('Phone number'), '0788000000');
    await tapSave(tester, 'Add beneficiary');

    expect(find.textContaining('You already have Annette'), findsOneWidget);
    await tester.tap(find.text('Go back'));
    await tester.pumpAndSettle();
    expect(ledger.beneficiaries.active(), hasLength(1));
  });

  testWidgets('says who already has a number', (tester) async {
    add('Annette');
    await pump(tester, BeneficiariesScreen(ledger: ledger));
    await tester.tap(find.byTooltip('Add beneficiary'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name'), 'Bosco');
    await tester.enterText(field('Phone number'), '0788123456');
    await tapSave(tester, 'Add beneficiary');

    expect(find.textContaining('already saved for Annette'), findsOneWidget);
    expect(ledger.beneficiaries.active(), hasLength(1));
  });

  testWidgets('edits a beneficiary', (tester) async {
    add('Annette');
    await pump(tester, BeneficiariesScreen(ledger: ledger));

    await tester.tap(find.text('Annette'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit beneficiary'));
    await tester.pumpAndSettle();
    expect(find.text('+250 788 123 456'), findsOneWidget);
    await tester.enterText(field('Name'), 'Annette M');
    await tapSave(tester, 'Save changes');

    // The details show the change, and so does the list behind them.
    expect(find.text('Annette M'), findsOneWidget);
    expect(find.text('Beneficiary details'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Annette M'), findsOneWidget);
  });

  testWidgets('archives and restores a beneficiary', (tester) async {
    add('Annette');
    await pump(tester, BeneficiariesScreen(ledger: ledger));

    await tester.tap(find.text('Annette'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit beneficiary'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Archive beneficiary'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Archive'));
    await tester.pumpAndSettle();

    expect(find.text('Archived'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Annette'), findsNothing);
    await tester.tap(find.text('Show archived (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    expect(find.text('Annette'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
  });

  testWidgets('search narrows the list', (tester) async {
    add('Annette');
    add('Bosco', identifier: '0788000000');
    await pump(tester, BeneficiariesScreen(ledger: ledger));

    await tester.enterText(find.byType(TextField).first, 'bos');
    await tester.pumpAndSettle();
    expect(find.text('Annette'), findsNothing);
    expect(find.text('Bosco'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'nobody');
    await tester.pumpAndSettle();
    expect(find.text('No beneficiaries match your search.'), findsOneWidget);
  });

  group('recording a payment', () {
    late String wallet;

    setUp(() {
      wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100000,
      );
    });

    Future<void> startPayment(WidgetTester tester) async {
      await pump(
        tester,
        AddTransactionScreen(ledger: ledger, accountId: wallet),
      );
      await tester.tap(find.text('Payment'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Amount'), '500');
    }

    Future<void> choose(WidgetTester tester, String name) async {
      await tester.ensureVisible(find.byTooltip('Choose a saved beneficiary'));
      await tester.tap(find.byTooltip('Choose a saved beneficiary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('reuses a saved beneficiary without retyping', (tester) async {
      final id = add('Annette');
      await startPayment(tester);
      await choose(tester, 'Annette');
      expect(tester.testTextInput.isVisible, isFalse);

      expect(find.text('MTN MoMo · +250 788 123 456'), findsOneWidget);
      await tapSave(tester, 'Save transaction');

      final item = ledger.activities(accountId: wallet).first;
      expect(item.counterpartyName, 'Annette');
      expect(ledger.transaction(item.id).beneficiaryId, id);
      expect(
        ledger.transaction(item.id).counterpartyIdentifier,
        '250788123456',
      );
      expect(ledger.beneficiaries.recent().single.id, id);
    });

    testWidgets('picks the category their latest payments agree on', (
      tester,
    ) async {
      final id = add('Annette');
      for (var day = 1; day <= 3; day++) {
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: 1000,
          idempotencyKey: 'before:$day',
          categoryId: 'category:family',
          beneficiaryId: id,
          occurredAt: DateTime(2026, 11, day),
        );
      }
      await startPayment(tester);
      await tester.ensureVisible(find.byTooltip('Choose a saved beneficiary'));
      await tester.tap(find.byTooltip('Choose a saved beneficiary'));
      await tester.pumpAndSettle();
      // Annette is in the recent circles too.
      await tester.tap(find.text('Annette').last);
      await tester.pumpAndSettle();
      // The button sits on the screen's edge here, so it's pressed directly.
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save transaction'),
          )
          .onPressed!();
      await tester.pumpAndSettle();

      final item = ledger
          .activities(accountId: wallet)
          .firstWhere((item) => item.amountOn(wallet) == -500);
      expect(ledger.transaction(item.id).beneficiaryId, id);
      expect(item.categoryId, 'category:family');
    });

    testWidgets('typing another name drops the saved beneficiary', (
      tester,
    ) async {
      add('Annette');
      await startPayment(tester);
      await choose(tester, 'Annette');
      await tester.enterText(field('Paid to'), 'Someone else');
      await tester.pumpAndSettle();
      expect(find.text('MTN MoMo · +250 788 123 456'), findsNothing);
      await tapSave(tester, 'Save transaction');

      final item = ledger.activities(accountId: wallet).first;
      expect(item.counterpartyName, 'Someone else');
      expect(ledger.transaction(item.id).beneficiaryId, isNull);
      expect(ledger.transaction(item.id).counterpartyIdentifier, isNull);
    });

    testWidgets('still records a payment to someone unsaved', (tester) async {
      await startPayment(tester);
      await tester.enterText(field('Paid to'), 'Someone');
      await tapSave(tester, 'Save transaction');

      expect(
        ledger.activities(accountId: wallet).first.counterpartyName,
        'Someone',
      );
    });

    testWidgets('picking hides archived beneficiaries', (tester) async {
      add('Annette');
      ledger.beneficiaries.archive(add('Old', identifier: '0788000000'));
      await startPayment(tester);
      await tester.ensureVisible(find.byTooltip('Choose a saved beneficiary'));
      await tester.tap(find.byTooltip('Choose a saved beneficiary'));
      await tester.pumpAndSettle();

      expect(find.text('Annette'), findsOneWidget);
      expect(find.textContaining('archived'), findsNothing);
      expect(find.text('Old'), findsNothing);
    });
  });

  group('recent beneficiaries', () {
    late String wallet;

    setUp(() {
      wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100000,
      );
    });

    void pay(String id) => ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 100,
      beneficiaryId: id,
      idempotencyKey: 'pay-$id',
    );

    testWidgets('show as circles with initials, not cards', (tester) async {
      pay(add('Annette Mukamana'));
      await pump(tester, BeneficiariesScreen(ledger: ledger));

      expect(find.text('Annette'), findsOneWidget);
      expect(find.text('AM'), findsOneWidget);
      // Once in the circle and once in the full list.
      expect(find.text('Annette Mukamana'), findsOneWidget);
      expect(find.text('MTN MoMo · +250 788 123 456'), findsOneWidget);
    });

    testWidgets('opening a circle shows that beneficiary', (tester) async {
      pay(add('Annette'));
      await pump(tester, BeneficiariesScreen(ledger: ledger));

      await tester.tap(find.text(initialsOf('Annette')));
      await tester.pumpAndSettle();

      expect(find.text('Beneficiary details'), findsOneWidget);
    });

    testWidgets('choosing a circle returns that beneficiary', (tester) async {
      final id = add('Annette');
      pay(id);
      Beneficiary? chosen;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              chosen = await Navigator.of(context).push<Beneficiary>(
                MaterialPageRoute(
                  builder: (_) =>
                      BeneficiariesScreen(ledger: ledger, isPicking: true),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(initialsOf('Annette')));
      await tester.pumpAndSettle();

      expect(chosen?.id, id);
    });

    testWidgets('search hides them', (tester) async {
      pay(add('Annette'));
      await pump(tester, BeneficiariesScreen(ledger: ledger));

      await tester.enterText(find.byType(TextField).first, 'ann');
      await tester.pumpAndSettle();

      expect(find.byType(CircleAvatar), findsNothing);
    });

    testWidgets('five long names fit at large text', (tester) async {
      for (var i = 0; i < 5; i++) {
        pay(add('A very long beneficiary name $i', identifier: '078800000$i'));
      }
      await pump(tester, BeneficiariesScreen(ledger: ledger), textScale: 2);

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });

  testWidgets('fits a compact phone at large text', (tester) async {
    add('A beneficiary with a very long name indeed');
    add('Bosco', identifier: '0788000000');
    await pump(tester, BeneficiariesScreen(ledger: ledger), textScale: 2);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Bosco'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
