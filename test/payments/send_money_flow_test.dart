import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/beneficiaries/beneficiary_detail_screen.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/payments/payment_status.dart';
import 'package:ranga/payments/rails/ussd_rail.dart';
import 'package:ranga/payments/send_money_screen.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/transactions/activity_labels.dart';

import '../support/test_database.dart';

class _FakeDialer implements UssdDialer {
  bool opens = true;
  final List<String> opened = [];

  @override
  Future<bool> open(String code) async {
    opened.add(code);
    return opens;
  }
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late _FakeDialer dialer;
  late PaymentOrchestrator payments;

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
    dialer = _FakeDialer();
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(dialer)]),
    );
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester, {
    Widget? screen,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: screen ?? SendMoneyScreen(ledger: ledger, payments: payments),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> fillIn(
    WidgetTester tester, {
    String number = '0728 123 456',
    String amount = '5000',
  }) async {
    await tester.enterText(field('Destination number'), number);
    await tester.enterText(field('Amount'), amount);
    await tapButton(tester, 'Continue');
  }

  Future<void> throughToResult(WidgetTester tester) async {
    await pump(tester);
    await fillIn(tester);
    await tapButton(tester, 'Confirm and dial');
  }

  testWidgets('asks only for the number, amount, and category', (tester) async {
    await pump(tester);

    expect(find.text('Send money'), findsOneWidget);
    expect(find.text('Destination number'), findsOneWidget);
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('Category'), findsOneWidget);
    // One wallet needs no choosing.
    expect(find.text('From'), findsNothing);
  });

  testWidgets('refuses an invalid number or amount', (tester) async {
    await pump(tester);

    await fillIn(tester, number: '12345', amount: '0');

    expect(find.textContaining('Rwandan mobile number'), findsOneWidget);
    expect(find.text('Enter an amount above zero.'), findsOneWidget);
    expect(find.text('Review payment'), findsNothing);
  });

  testWidgets('review shows the details and what will be dialled', (
    tester,
  ) async {
    await pump(tester);

    await fillIn(tester);

    expect(find.text('Review payment'), findsOneWidget);
    expect(find.text('RWF 5,000'), findsOneWidget);
    expect(find.text('+250 728 123 456'), findsOneWidget);
    expect(find.text('MoMo · MTN MoMo'), findsOneWidget);
    expect(find.text('Uncategorized'), findsOneWidget);
    expect(find.text('Will dial'), findsOneWidget);
    expect(find.text('*182*1*2*0728123456*5000#'), findsOneWidget);
    expect(find.textContaining('may be charged more'), findsOneWidget);
    // The code gets the row's full width, so it isn't split across columns.
    expect(
      tester.getTopLeft(find.text('*182*1*2*0728123456*5000#')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Will dial')).dy),
    );
    // Nothing is saved or dialled until the person confirms.
    expect(dialer.opened, isEmpty);
    expect(database.db.select('SELECT 1 FROM payment_intents'), isEmpty);
  });

  testWidgets('going back from review saves nothing', (tester) async {
    await pump(tester);
    await fillIn(tester);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(field('Amount'), findsOneWidget);
    expect(find.text('5000'), findsOneWidget);
    expect(database.db.select('SELECT 1 FROM payment_intents'), isEmpty);
  });

  testWidgets('confirming dials once and doesn\'t claim success', (
    tester,
  ) async {
    await throughToResult(tester);

    expect(dialer.opened, ['*182*1*2*0728123456*5000#']);
    expect(find.text('Did the payment go through?'), findsOneWidget);
    expect(find.textContaining('RNG-'), findsOneWidget);
    expect(ledger.balanceOf(wallet), 100000);
  });

  testWidgets('saying it went through records it once', (tester) async {
    await throughToResult(tester);

    await tapButton(tester, 'Yes, it went through');

    expect(find.text('Payment recorded'), findsOneWidget);
    expect(find.text('Yes, it went through'), findsNothing);
    expect(ledger.balanceOf(wallet), 95000);
    final item = ledger.activities(accountId: wallet).first;
    expect(item.evidence, TransactionEvidence.userReported);
    expect(item.origin, TransactionOrigin.initiated);
    expect(item.counterpartyIdentifier, '250728123456');
    // With no saved name, the number is what identifies the payment.
    expect(itemTitle(item), '+250 728 123 456');
    expect(find.text(item.reference), findsOneWidget);
  });

  testWidgets('saying it failed or was cancelled changes nothing', (
    tester,
  ) async {
    await throughToResult(tester);

    await tapButton(tester, 'I cancelled it');

    expect(find.text('Payment cancelled'), findsOneWidget);
    expect(ledger.balanceOf(wallet), 100000);
    expect(find.text('Dial again'), findsNothing);
  });

  testWidgets('dialling again after a report warns about paying twice', (
    tester,
  ) async {
    await throughToResult(tester);
    await tapButton(tester, 'No, it failed');
    expect(find.text('It didn\'t go through'), findsOneWidget);

    await tapButton(tester, 'Dial again');
    expect(find.textContaining('pay twice'), findsOneWidget);
    await tapButton(tester, 'Go back');
    expect(dialer.opened, hasLength(1));

    await tapButton(tester, 'Dial again');
    await tapButton(tester, 'It didn\'t go, dial again');
    expect(dialer.opened, hasLength(2));
    expect(find.text('Did the payment go through?'), findsOneWidget);
  });

  testWidgets('when the code can\'t open, it can dial again without warning', (
    tester,
  ) async {
    dialer.opens = false;
    await throughToResult(tester);

    expect(find.text('It didn\'t go through'), findsOneWidget);
    expect(find.textContaining('Phone permission'), findsOneWidget);

    dialer.opens = true;
    await tapButton(tester, 'Dial again');

    expect(find.textContaining('pay twice'), findsNothing);
    expect(find.text('Did the payment go through?'), findsOneWidget);
  });

  testWidgets('coming back to the app waits for the person', (tester) async {
    await throughToResult(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      payments.waiting().single.status,
      PaymentStatus.awaitingConfirmation,
    );
    expect(find.text('Did the payment go through?'), findsOneWidget);
  });

  testWidgets('a waiting payment can be reopened, and the form is clear', (
    tester,
  ) async {
    await throughToResult(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.textContaining('Waiting: RWF 5,000'), findsOneWidget);
    expect(find.text('5000'), findsNothing);

    await tester.tap(find.textContaining('Waiting: RWF 5,000'));
    await tester.pumpAndSettle();
    await tapButton(tester, 'Yes, it went through');
    await tapButton(tester, 'Done');

    expect(find.textContaining('Waiting:'), findsNothing);
    expect(ledger.balanceOf(wallet), 95000);
  });

  testWidgets('the chosen category is what gets recorded', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transport').last);
    await tester.pumpAndSettle();
    await fillIn(tester);

    expect(find.text('Transport'), findsOneWidget);
    await tapButton(tester, 'Confirm and dial');
    await tapButton(tester, 'Yes, it went through');

    expect(
      ledger.activities(accountId: wallet).first.categoryName,
      'Transport',
    );
  });

  testWidgets('with several wallets, it asks which', (tester) async {
    ledger.createAccount(
      name: 'Second',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 0,
    );
    await pump(tester);

    expect(find.text('From'), findsOneWidget);
  });

  testWidgets('only offers accounts that can pay', (tester) async {
    ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'BK',
      openingBalanceMinor: 0,
    );
    await pump(tester);

    expect(find.text('From'), findsNothing);
  });

  group('from a beneficiary', () {
    late String annette;

    setUp(() {
      annette = ledger.beneficiaries.add(
        name: 'Annette',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
    });

    testWidgets('Send money starts with their details', (tester) async {
      await pump(
        tester,
        screen: BeneficiaryDetailScreen(
          ledger: ledger,
          beneficiaryId: annette,
          payments: payments,
        ),
      );

      await tapButton(tester, 'Send money');
      expect(find.text('+250 788 123 456'), findsOneWidget);

      await tester.enterText(field('Amount'), '2000');
      await tapButton(tester, 'Continue');
      expect(find.text('*182*1*1*0788123456*2000#'), findsOneWidget);
      await tapButton(tester, 'Confirm and dial');
      await tapButton(tester, 'Yes, it went through');

      expect(ledger.beneficiaries.recent().single.id, annette);
      final item = ledger.activities(accountId: wallet).first;
      expect(item.counterpartyName, 'Annette');
    });

    testWidgets('choosing one fills the number in, and typing drops it', (
      tester,
    ) async {
      await pump(tester);

      await tester.tap(find.byTooltip('Choose a saved beneficiary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annette'));
      await tester.pumpAndSettle();

      expect(find.text('+250 788 123 456'), findsOneWidget);
      expect(find.text('Annette'), findsOneWidget);

      await tester.enterText(field('Destination number'), '0728123456');
      await tester.pumpAndSettle();
      expect(find.text('Annette'), findsNothing);
    });

    testWidgets('a merchant says it can\'t be paid yet', (tester) async {
      final shop = ledger.beneficiaries.add(
        name: 'Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '12345',
      );
      await pump(
        tester,
        screen: SendMoneyScreen(
          ledger: ledger,
          payments: payments,
          beneficiary: ledger.beneficiaries.byId(shop),
        ),
      );

      await tester.enterText(field('Amount'), '2000');
      await tapButton(tester, 'Continue');

      expect(find.textContaining('merchant codes'), findsOneWidget);
      expect(find.text('Review payment'), findsNothing);
    });

    testWidgets('without payments, Send money looks unavailable', (
      tester,
    ) async {
      await pump(
        tester,
        screen: BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: annette),
      );

      final send = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(send.onPressed, isNull);
    });
  });

  testWidgets('every step fits a compact phone at large text', (tester) async {
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);

    await fillIn(tester);
    expect(tester.takeException(), isNull);

    await tapButton(tester, 'Confirm and dial');
    expect(tester.takeException(), isNull);

    await tapButton(tester, 'Yes, it went through');
    expect(tester.takeException(), isNull);
  });
}
