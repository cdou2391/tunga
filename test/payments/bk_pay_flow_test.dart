import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/merchant_qr.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/bk_app_rail.dart';
import 'package:tunga/payments/rails/bk_link.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

class _Launcher implements BkAppLauncher {
  final opened = <BkTransferLink>[];

  @override
  Future<BkAppLaunch> open(BkTransferLink link) async {
    opened.add(link);
    return BkAppLaunch.opened;
  }
}

class _Scanner implements QrScanner {
  String? next;

  @override
  Future<String?> scan([BuildContext? context]) async => next;
}

void main() {
  // Made up, in BK's format. Never a real account.
  const payee = '000400000000001';
  const open = 'bkmobile://pay/transfer/$payee';
  const asking = '$open?amount=10000&currency=RWF';

  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late _Launcher launcher;
  late _Scanner scanner;
  late String momo;
  String? bk;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    momo = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    bk = null;
    launcher = _Launcher();
    scanner = _Scanner();
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer()), BkAppRail(launcher)]),
    );
  });
  tearDown(() => database.dispose());

  String addBk() => bk = ledger.createAccount(
    name: 'BK current',
    type: TrackedAccountType.bank,
    institution: 'Bank of Kigali',
    openingBalanceMinor: 500000,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
  }

  Future<void> openPay(WidgetTester tester, {String? from}) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: SendMoneyScreen(
          ledger: ledger,
          payments: payments,
          scanner: scanner,
          sourceAccountId: from,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('from BK, Pay is a transfer to a BK account', (tester) async {
    await openPay(tester, from: addBk());

    expect(find.text('TO BK ACCOUNT'), findsOneWidget);
    expect(find.byKey(const ValueKey('payment-type-Pay')), findsNothing);
    expect(find.text('Momo'), findsNothing);
    expect(find.byTooltip('Contacts'), findsNothing);
    expect(find.byTooltip('Scan BK code'), findsOneWidget);
  });

  testWidgets('MoMo is still where Pay starts, with BK there too', (
    tester,
  ) async {
    addBk();
    await openPay(tester);

    expect(find.text('MoMo'), findsOneWidget);
    expect(find.text('TO BK ACCOUNT'), findsNothing);
  });

  testWidgets('typing the account and amount opens BK Mobile with both', (
    tester,
  ) async {
    await openPay(tester, from: addBk());

    await type(tester, payee);
    expect(find.text('0004 0000 0000 001'), findsOneWidget);
    await type(tester, '5000');
    await tap(tester, find.byKey(const ValueKey('keypad-next')));

    expect(find.text('via BK Mobile'), findsOneWidget);
    expect(find.text('Continue to BK Mobile'), findsOneWidget);
    expect(find.textContaining('Add a reason'), findsOneWidget);
    expect(launcher.opened, isEmpty);

    await tap(tester, find.text('Continue to BK Mobile'));

    expect(launcher.opened.single.uri, '$open?amount=5000&currency=RWF');
    final intent = payments.waiting().single;
    expect(intent.destinationIdentifier, payee);
    expect(intent.provider, 'Bank of Kigali');
    expect(ledger.balanceOf(bk!), 500000);
  });

  testWidgets('a short account number isn\'t enough', (tester) async {
    await openPay(tester, from: addBk());

    await type(tester, '12345');
    await tap(tester, find.byKey(const ValueKey('keypad-next')));

    expect(
      find.text('Enter the 15-digit Bank of Kigali account number.'),
      findsOneWidget,
    );
    expect(launcher.opened, isEmpty);
  });

  group('paying the BK account itself', () {
    Future<void> payTo(WidgetTester tester, String account) async {
      await type(tester, account);
      await type(tester, '5000');
      await tap(tester, find.byKey(const ValueKey('keypad-next')));
    }

    testWidgets('is refused when its whole number is saved', (tester) async {
      final id = addBk();
      ledger.updateAccount(
        accountId: id,
        name: 'BK current',
        institution: 'Bank of Kigali',
        maskedIdentifier: '000400000007325',
      );
      await openPay(tester, from: id);

      await payTo(tester, '000400000007325');

      expect(
        find.text(
          'That\'s the account you\'re paying from. Choose someone else.',
        ),
        findsOneWidget,
      );
      expect(find.text('Continue to BK Mobile'), findsNothing);
    });

    testWidgets('is asked about when only its last digits are saved', (
      tester,
    ) async {
      final id = addBk();
      ledger.updateAccount(
        accountId: id,
        name: 'BK current',
        institution: 'Bank of Kigali',
        maskedIdentifier: '7325',
      );
      await openPay(tester, from: id);

      await payTo(tester, '000400000007325');
      expect(find.text('Paying your own account?'), findsOneWidget);
      await tap(tester, find.text('Go back'));
      expect(find.text('Continue to BK Mobile'), findsNothing);

      await tap(tester, find.byKey(const ValueKey('keypad-next')));
      await tap(tester, find.text('It\'s someone else\'s'));
      expect(find.text('Continue to BK Mobile'), findsOneWidget);
    });
  });

  group('a scanned BK code', () {
    testWidgets('moves to the BK account and sets the amount it asks for', (
      tester,
    ) async {
      addBk();
      scanner.next = asking;
      await openPay(tester);
      await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));

      await tap(tester, find.byTooltip('Scan QR code'));

      expect(find.text('BK current'), findsOneWidget);
      expect(find.text('0004 0000 0000 001'), findsOneWidget);
      expect(find.text('The amount this code asks for.'), findsOneWidget);

      // It can't be typed over.
      await type(tester, '5');
      expect(find.textContaining('This code asks for'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('keypad-next')));
      await tap(tester, find.text('Continue to BK Mobile'));

      expect(launcher.opened.single.uri, asking);
    });

    testWidgets('that leaves the amount open waits for one', (tester) async {
      scanner.next = open;
      await openPay(tester, from: addBk());

      await tap(tester, find.byTooltip('Scan BK code'));
      await tap(tester, find.byKey(const ValueKey('keypad-next')));

      expect(find.text('Enter an amount above zero.'), findsOneWidget);
      expect(launcher.opened, isEmpty);

      await type(tester, '10000');
      await tap(tester, find.byKey(const ValueKey('keypad-next')));
      await tap(tester, find.text('Continue to BK Mobile'));

      // Once entered, it's the link a code asking for it would hold.
      expect(launcher.opened.single.uri, asking);
    });

    testWidgets('picks the beneficiary it\'s saved for', (tester) async {
      ledger.beneficiaries.add(
        name: 'Test Person',
        partyType: PartyType.person,
        kind: DestinationKind.bankAccount,
        provider: 'Bank of Kigali',
        identifier: payee,
      );
      scanner.next = open;
      await openPay(tester, from: addBk());

      await tap(tester, find.byTooltip('Scan BK code'));

      expect(find.text('Test Person'), findsOneWidget);
    });

    testWidgets('without a BK account, says how to pay it', (tester) async {
      scanner.next = asking;
      await openPay(tester);
      await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));

      await tap(tester, find.byTooltip('Scan QR code'));

      expect(
        find.text('To pay a BK code, add your Bank of Kigali account first.'),
        findsOneWidget,
      );
      expect(find.text('MoMo'), findsOneWidget);
    });

    testWidgets('choosing another account frees the amount', (tester) async {
      scanner.next = asking;
      await openPay(tester, from: addBk());
      await tap(tester, find.byTooltip('Scan BK code'));

      await tap(tester, find.text('BK current'));
      await tap(tester, find.text('MoMo').last);

      expect(find.text('The amount this code asks for.'), findsNothing);
      expect(find.text('0004 0000 0000 001'), findsNothing);
      expect(find.byKey(const ValueKey('payment-type-Pay')), findsOneWidget);
    });
  });

  testWidgets('a MoMo Pay code scanned from BK moves to MoMo', (tester) async {
    scanner.next = '000123@momopay';
    await openPay(tester, from: addBk());

    await tap(tester, find.byTooltip('Scan BK code'));

    expect(find.text('MoMo'), findsOneWidget);
    expect(find.text('000123'), findsOneWidget);
    expect(find.text('MERCHANT CODE'), findsOneWidget);
  });

  testWidgets('after BK Mobile, the payment waits for an answer', (
    tester,
  ) async {
    await openPay(tester, from: addBk());
    await type(tester, payee);
    await type(tester, '5000');
    await tap(tester, find.byKey(const ValueKey('keypad-next')));
    await tap(tester, find.text('Continue to BK Mobile'));

    expect(find.text('Did the payment go through?'), findsOneWidget);
    expect(find.text('Yes, it went through'), findsOneWidget);

    await tap(tester, find.text('No, it failed'));
    expect(find.text('Open BK Mobile again'), findsOneWidget);
    expect(payments.waiting(), isEmpty);
    expect(payments.didNotGo().single.status, PaymentStatus.failed);
    expect(momo, isNotEmpty);
  });
}
