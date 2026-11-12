import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/accounts/accounts_screen.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/account_finder.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/payments/provider_messages.dart';
import 'package:ranga/payments/sms_history.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_message_source.dart';
import '../support/test_database.dart';

// All made up, in the providers' formats.
SmsText _momo(String body, String at) =>
    SmsText(sender: 'M-Money', body: body, receivedAt: DateTime.parse(at));

SmsText _bk(String body, String at) =>
    SmsText(sender: 'BK BANK', body: body, receivedAt: DateTime.parse(at));

final _momoChain = [
  _momo(
    'You have received 10000 RWF from TEST PERSON (*********915) at '
        '2026-10-01 10:00:00. Message from sender: x. Balance:42210 RWF. FT '
        'Id: 31750000001.',
    '2026-10-01T10:00:00+02:00',
  ),
  _momo(
    '*165*S*5000 RWF transferred to Test PERSON (250788123456) at 2026-10-02 '
        '18:47:49 .Fee: 20RWF.Balance: 37190RWF.',
    '2026-10-02T18:47:49+02:00',
  ),
  _momo(
    'TxId:31750000003*S*Your payment of 1,000 RWF to TEST SHOP Limited '
        '1234567 was completed at 2026-10-03 16:37:47.  Balance: 36,190 RWF. '
        'Fee 0 RWF.*EN#.',
    '2026-10-03T16:37:47+02:00',
  ),
];

SmsText _bkAlert({
  required String digits,
  required String verb,
  required String amount,
  required String balance,
  required String ref,
  required String day,
  String currency = 'RWF',
}) => _bk(
  'Dear TEST PERSON, your account ********$digits has been $verb '
      '$currency$amount. Ref: $ref on $day-10-2026 18:00:00. Txn Description: '
      'Test . Txn Charge: ${currency}0. Notification Charge: ${currency}0. '
      'Available Balance: $currency$balance. For inquiries call BK: 250700000000.',
  '2026-10-${day}T18:00:00+02:00',
);

final _bkChain = [
  _bkAlert(
    digits: '5678',
    verb: 'credited',
    amount: '7,000',
    balance: '17,000',
    ref: 'FT00000TEST1',
    day: '04',
  ),
  _bkAlert(
    digits: '5678',
    verb: 'debited',
    amount: '2,000',
    balance: '15,000',
    ref: 'FT00000TEST2',
    day: '05',
  ),
  _bkAlert(
    digits: '5678',
    verb: 'debited',
    amount: '1,000',
    balance: '14,000',
    ref: 'FT00000TEST3',
    day: '06',
  ),
];

// A transfer between BK and MoMo, as both texts about it.
List<SmsText> _bkToMoMo({
  String phone = '0788123783',
  bool momoTexts = true,
}) => [
  SmsText(
    sender: 'BKeBANK',
    body:
        'TRANSFER - EKASH Beneficiary: Test PERSON Credited account: $phone '
        'Debited account: 100000005678 Amount:RWF 4000.00 Transaction '
        'Charge:RWF 20 Event #:FT000000031 Status: COMPLETED Date: '
        '2026-10-08 12:00:00.100 Channel:MOBILE Available Balance:RWF 9,980 '
        'For enquiry call BK:0000/0000',
    receivedAt: DateTime.parse('2026-10-08T12:00:01+02:00'),
  ),
  if (momoTexts)
    _momo(
      'You have received 4000 RWF from TEST PERSON (*********915) at '
          '2026-10-08 12:00:03. Message from sender: '
          'Sender:TEST PERSON,AcctId:100000005678,FSPId:040,FSP:Bank of '
          'Kigali. Balance:40190 RWF. FT Id: 31750000031.',
      '2026-10-08T12:00:03+02:00',
    ),
];

List<SmsText> _moMoToBk() => [
  SmsText(
    sender: 'BKeBANK',
    body:
        'TRANSFER - EKASH Sender Test PERSON Beneficiary: TEST PERSON '
        'Credited account: 100000005678 Debited account: 250788123783 '
        'Amount: 1000.00 Event #: FT000000032Status: COMPLETED '
        'Date: 2026-10-09T09:00:00+02:00',
    receivedAt: DateTime.parse('2026-10-09T09:00:01+02:00'),
  ),
  _momo(
    'TransactionId: 40000000032 Your payment of 1000 RWF to TEST PERSON at '
        'BANK OF KIGALI with token and ET Id:  SUCCESSFUL at '
        '2026-10-09T09:00:00.066+02:00.Fee:20 RWF. Balance 39170 RWF.',
    '2026-10-09T09:00:00+02:00',
  ),
];

void main() {
  late TestDatabase database;
  late Ledger ledger;
  final now = DateTime.parse('2026-11-06T15:00:00+02:00');

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
  });

  tearDown(() => database.dispose());

  test('finds MoMo, and each BK account by its last digits', () {
    final found = accountsInTexts([
      ..._bkChain,
      _bkAlert(
        digits: '9012',
        verb: 'credited',
        amount: '300.00',
        balance: '301.34',
        ref: 'FT00000TEST9',
        day: '07',
        currency: 'USD',
      ),
      ..._momoChain,
    ], ledger);

    expect(found.map((account) => account.suggestedName), [
      'MoMo',
      'BK 5678',
      'BK 9012',
    ]);
    final momo = found[0];
    expect(momo.type, TrackedAccountType.mobileWallet);
    expect(momo.balanceMinor, 36190);
    expect(momo.asOf, DateTime.parse('2026-10-03T16:37:47+02:00'));
    expect(momo.texts, 3);
    expect(momo.isTrusted, isTrue);

    final bank = found[1];
    expect(bank.provider, 'Bank of Kigali');
    expect(bank.balanceMinor, 14000);
    expect(bank.isTrusted, isTrue);

    final dollars = found[2];
    expect(dollars.currency, 'USD');
    expect(dollars.balanceMinor, 30134);
  });

  test('a single text, as a faked one would be, is left to check', () {
    final found = accountsInTexts([_momoChain.first], ledger);

    expect(found.single.isTrusted, isFalse);
  });

  test('texts whose balances don\'t follow on are left to check', () {
    final found = accountsInTexts([
      _momoChain[0],
      _momo(
        '*165*S*5000 RWF transferred to Test PERSON (250788123456) at '
            '2026-10-02 18:47:49 .Fee: 20RWF.Balance: 99999RWF.',
        '2026-10-02T18:47:49+02:00',
      ),
      _momoChain[2],
    ], ledger);

    expect(found.single.isTrusted, isFalse);
  });

  test('accounts Ranga already tracks aren\'t found again', () {
    ledger.createAccount(
      name: 'My wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 0,
    );
    ledger.createAccount(
      name: 'Savings',
      type: TrackedAccountType.bank,
      institution: 'Bank of Kigali',
      maskedIdentifier: '5678',
      openingBalanceMinor: 0,
    );

    expect(accountsInTexts([..._momoChain, ..._bkChain], ledger), isEmpty);
  });

  test('accounts the person turned down aren\'t offered again', () {
    final found = accountsInTexts(
      [..._momoChain, ..._bkChain],
      ledger,
      skipped: {'momo'},
    );

    expect(found.single.key, 'bk:5678');
  });

  group('the MoMo number', () {
    test('comes from a transfer both BK and MTN texted', () {
      final found = accountsInTexts([..._momoChain, ..._bkToMoMo()], ledger);

      expect(found.first.isWallet, isTrue);
      expect(found.first.digits, '3783');
    });

    test('either way round', () {
      final found = accountsInTexts([..._momoChain, ..._moMoToBk()], ledger);

      expect(found.first.digits, '3783');
    });

    test('isn\'t taken from a transfer to someone else', () {
      final found = accountsInTexts([
        ..._momoChain,
        ..._bkToMoMo(phone: '0788555111', momoTexts: false),
      ], ledger);

      expect(found.first.digits, isNull);
    });

    test('is offered for a wallet tracked without one', () {
      final wallet = ledger.createAccount(
        name: 'My wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 0,
      );

      final found = accountsInTexts(
        [..._bkToMoMo(), ..._moMoToBk()],
        ledger,
        skipped: {'bk:5678'},
      );
      final number = found.single;
      expect(number.isNumberOnly, isTrue);
      expect(number.suggestedName, 'My wallet');
      expect(number.isTrusted, isTrue);

      number.addTo(ledger, number.suggestedName);
      expect(ledger.account(wallet).maskedIdentifier, '3783');
      expect(ledger.accounts(), hasLength(1));
      // Saved, it isn't offered again.
      expect(
        accountsInTexts(_bkToMoMo(), ledger, skipped: {'bk:5678'}),
        isEmpty,
      );
    });
  });

  group('adding them', () {
    late PaymentOrchestrator payments;
    late FakeMessageSource source;
    late SmsHistoryController controller;

    setUp(() {
      payments = PaymentOrchestrator(
        database.db,
        ledger,
        const RailRegistry([]),
        now: () => now,
      );
      source = FakeMessageSource()
        ..smsAllowed = true
        ..history = [..._momoChain, ..._bkChain];
      controller = SmsHistoryController()
        ..attach(
          inbox: source,
          importer: SmsHistoryImport(
            ledger: ledger,
            payments: payments,
            now: () => now,
          ),
        );
    });

    test('nothing is imported until there\'s an account for it', () async {
      await controller.runIfNeverRun();

      expect(ledger.lastSmsImport(), isNull);
    });

    test('each chosen one is added with its history', () async {
      final found = await controller.findAccounts();
      expect(found, hasLength(2));

      controller.addFoundAccounts({found[0]: 'Wallet'}, skipped: [found[1]]);
      // The import starts by itself.
      await Future<void>.delayed(Duration.zero);
      while (controller.isRunning) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      final wallet = ledger.accounts().single;
      expect(wallet.name, 'Wallet');
      expect(ledger.balanceOf(wallet.id), 36190);
      // It starts just before its oldest text.
      expect(
        ledger.historyStart(wallet.id),
        DateTime.parse('2026-10-01T09:59:59+02:00'),
      );
      expect(
        ledger
            .activities(accountId: wallet.id)
            .where((item) => item.messageSender == 'M-Money'),
        hasLength(3),
      );

      // The one turned down isn't offered again.
      expect(await controller.findAccounts(), isEmpty);
    });
    testWidgets('Accounts offers them, and adds the ticked ones', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(
        () => tester.pumpWidget(
          MaterialApp(
            theme: buildRangaTheme(),
            // Above the navigator, as in the app, so every screen finds it.
            builder: (context, child) =>
                SmsHistoryScope(notifier: controller, child: child!),
            home: AccountsScreen(ledger: ledger),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 accounts found in your texts'), findsOneWidget);
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('Accounts found'), findsOneWidget);
      // Both follow on from text to text, so both start ticked.
      expect(find.text('Add 2 accounts'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 1 account'));
      for (var i = 0; i < 100 && controller.isRunning; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      await tester.pumpAndSettle();

      expect(find.text('2 accounts found in your texts'), findsNothing);
      expect(ledger.accounts().single.name, 'MoMo');
      expect(ledger.skippedFoundAccounts(), {'bk:5678'});
    });
  });
}
