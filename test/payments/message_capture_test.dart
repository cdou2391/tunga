import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/categories/category_keys.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/fx/exchange_rate.dart';
import 'package:tunga/ledger/currency.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/account_finder.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/provider_messages.dart';
import 'package:tunga/payments/rails/airtel_messages.dart';
import 'package:tunga/payments/rails/mtn_messages.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/transactions/activity_labels.dart';

import '../support/fake_message_source.dart';
import '../support/test_database.dart';

// All made up, in the format of the real messages.
String received({
  int amount = 10000,
  String id = '30000000001',
  String at = '2026-11-06 15:19:27',
  String sender =
      'Sender:TEST PERSON,AcctId:100000005678,FSPId:040,FSP:Bank of Kigali',
}) =>
    'You have received $amount RWF from TEST PERSON (*********915) at $at. '
    'Message from sender: $sender. Balance:42210 RWF. FT Id: $id.';

String receivedFromSomeone({int amount = 5000, String id = '30000000002'}) =>
    'You have received $amount RWF from SOME ONE (*********111) at '
    '2026-11-06 15:19:27. Message from sender: Thanks. Balance:42210 RWF. '
    'FT Id: $id.';

// Same amounts and timing as a reported batch; names and references are made up.
final incomingBatch = [
  for (final (amount, time, balance, id) in [
    (160000, '16:01:23', 194400, '30000000011'),
    (160000, '16:02:06', 354400, '30000000012'),
    (160000, '16:02:47', 514400, '30000000013'),
    (100000, '16:03:52', 614400, '30000000014'),
    (160000, '16:04:02', 774400, '30000000015'),
  ])
    'You have received $amount RWF from TEST SENDER $id (*********111) at '
        '2026-11-09 $time. Balance:$balance RWF. FT Id: $id',
];

class _ShowingMessages implements ProviderMessages {
  _ShowingMessages(this.messages);

  final List<String> messages;

  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<void> openSettings() async {}
  @override
  Future<List<String>> active() async => messages;
  @override
  Stream<String> get incoming => const Stream.empty();
}

String bankToMoMo({
  String event = 'FT000000001',
  String credited = '0788123783',
  String debited = '100000005678',
  int fee = 20,
}) =>
    'TRANSFER - EKASH Beneficiary: Test PERSON Credited account: $credited '
    'Debited account: $debited Amount:RWF 10000.00 Transaction Charge:RWF $fee '
    'Event #:$event Status: COMPLETED Date: 2026-11-06 15:19:25.764 '
    'Channel:MOBILE Available Balance:RWF 155,266 For enquiry call BK:0000/0000';

String moMoToBank() =>
    'TRANSFER - EKASH Sender Test PERSON Beneficiary: TEST PERSON '
    'Credited account: 100000005678 Debited account: 250788123783 '
    'Amount: 10000.00 Event #: FT000000002Status: COMPLETED '
    'Date: 2026-11-06T15:19:26+02:00';

String mtnToBank() =>
    'TransactionId: 40000000001 Your payment of 10000 RWF to TEST PERSON at '
    'BANK OF KIGALI with token and ET Id:  SUCCESSFUL at '
    '2026-11-06T15:19:26.066+02:00.Fee:20 RWF. Balance 32210 RWF.';

String mtnToMoMo() =>
    '*165*S*500 RWF transferred to Test PERSON (250788999999) at '
    '2026-11-06 15:19:27 .Fee: 20RWF.Balance: 42230RWF.Dial *182*1*3#';

// Made up, in the format of Airtel Money's and MTN's real texts about money
// moved between a person's own MoMo and Airtel Money wallets.
String airtelReceived({
  String id = 'CI261106.1519.A01380R',
  int amount = 1000,
  String from = '250788123783',
  int balance = 21000,
}) =>
    '151TID $id You have received RWF $amount from TEST PERSON $from in MTN '
    'Rwanda.Your NEW BALANCE is RWF $balance.';

String airtelSent({
  String id = 'MP261106.1519.E02821',
  int amount = 1000,
  String to = '0788123783',
  int balance = 18980,
}) =>
    '*165* TID $id*S* Money successfully sent to TEST PERSON $to in MTN . '
    'Amt ${amount == 1000 ? '1,000' : amount}. CHARGES Rwf 20. NEW BAL is Rwf '
    '$balance.. *EN#';

String mtnToAirtel() =>
    'TransactionId: 40000000009 Your payment of 1000 RWF to TEST PERSON at '
    'Airtel with token and ET Id:  SUCCESSFUL at '
    '2026-11-06T15:19:56.467+02:00.Fee: 20 RWF. Balance 48980 RWF.';

String momoFromAirtel() =>
    'You have received 1000 RWF from TEST PERSON on your mobile money account '
    'at 2026-11-06 15:19:35. Message from Sender:TEST PERSON,'
    'AcctId:XXXXXX058,FSP:Airtel. Your new balance:51000 RWF. Financial '
    'Transaction Id: 40000000010.';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late DateTime now;

  setUp(() {
    now = DateTime.parse('2026-11-06T15:00:00+02:00');
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer())]),
      now: () => now,
    );
  });

  tearDown(() => database.dispose());

  String addWallet({String? digits = '3783'}) => ledger.createAccount(
    name: 'MoMo',
    type: TrackedAccountType.mobileWallet,
    institution: 'MTN MoMo',
    fundingProvider: 'MTN MoMo',
    maskedIdentifier: digits,
    openingBalanceMinor: 50000,
  );

  String addBank({String? digits = '5678'}) => ledger.createAccount(
    name: 'BK',
    type: TrackedAccountType.bank,
    institution: 'Bank of Kigali',
    maskedIdentifier: digits,
    openingBalanceMinor: 200000,
  );

  group('reading', () {
    test('money received, with the bank it came from', () {
      final movement = readMoneyMovement(received())!;

      expect(movement.isOutgoing, isFalse);
      expect(movement.isFromBank, isFalse);
      expect(movement.amount, 10000);
      expect(movement.fee, 0);
      expect(movement.reference, '30000000001');
      expect(movement.counterpartyName, 'TEST PERSON');
      expect(movement.counterpartyNumber, '100000005678');
      expect(movement.counterpartyBank, 'Bank of Kigali');
      expect(
        movement.occurredAt.toUtc(),
        DateTime.utc(2026, 11, 6, 13, 19, 27),
      );
    });

    test('money received from someone with no bank details', () {
      final movement = readMoneyMovement(receivedFromSomeone())!;

      expect(movement.counterpartyName, 'SOME ONE');
      expect(movement.counterpartyNumber, isNull);
    });

    test('the bank\'s message about money leaving', () {
      final movement = readMoneyMovement(bankToMoMo())!;

      expect(movement.isOutgoing, isTrue);
      expect(movement.isFromBank, isTrue);
      expect(movement.amount, 10000);
      expect(movement.fee, 20);
      expect(movement.ownNumber, '100000005678');
      expect(movement.counterpartyNumber, '0788123783');
      expect(movement.reference, 'FT000000001');
      expect(
        movement.occurredAt.toUtc(),
        DateTime.utc(2026, 11, 6, 13, 19, 25, 764),
      );
    });

    test('the bank\'s message about money arriving', () {
      final movement = readMoneyMovement(moMoToBank())!;

      expect(movement.isOutgoing, isFalse);
      expect(movement.isFromBank, isTrue);
      expect(movement.ownNumber, '100000005678');
      expect(movement.counterpartyNumber, '250788123783');
      expect(movement.fee, 0);
    });

    test('MTN\'s messages about money leaving', () {
      final toBank = readMoneyMovement(mtnToBank())!;
      expect(toBank.isOutgoing, isTrue);
      expect(toBank.fee, 20);
      expect(toBank.counterpartyNumber, isNull);

      final toMoMo = readMoneyMovement(mtnToMoMo())!;
      expect(toMoMo.isOutgoing, isTrue);
      expect(toMoMo.amount, 500);
      expect(toMoMo.counterpartyNumber, '250788999999');
    });

    test('ignores anything else', () {
      expect(readMoneyMovement('Your bundle expires tomorrow'), isNull);
      expect(
        readMoneyMovement(bankToMoMo().replaceFirst('COMPLETED', 'PENDING')),
        isNull,
      );
    });
  });

  group('money received', () {
    for (final grouped in [false, true]) {
      test('five incoming FT IDs count once, grouped=$grouped', () async {
        now = DateTime.parse('2026-11-09T16:00:00+02:00');
        final wallet = addWallet();
        final showing = grouped ? [incomingBatch.join('\n\n')] : incomingBatch;
        final watcher = MessageWatcher(_ShowingMessages(showing), payments);

        await watcher.check();
        expect(ledger.balanceOf(wallet), 790000);
        expect(
          ledger.activities().where(
            (item) => item.type == TransactionType.income,
          ),
          hasLength(5),
        );
        await watcher.check();
        expect(ledger.balanceOf(wallet), 790000);
        expect(ledger.integrityProblems(), isEmpty);
      });
    }

    test('a wrapped incoming message keeps its FT ID and amount', () {
      final message = incomingBatch.first.replaceAll(' ', '\n');
      final movement = readMoneyMovement(message);
      expect(movement?.reference, '30000000011');
      expect(movement?.amount, 160000);
    });

    test(
      'wrapped and overlapping notification views count each FT ID once',
      () async {
        now = DateTime.parse('2026-11-09T16:00:00+02:00');
        final wallet = addWallet();
        final showing = [
          incomingBatch.first,
          incomingBatch
              .map((message) => message.replaceAll(' ', '\n'))
              .join('\n\n'),
          incomingBatch.last,
        ];
        final watcher = MessageWatcher(_ShowingMessages(showing), payments);

        await watcher.check();
        await watcher.check();
        expect(ledger.balanceOf(wallet), 790000);
        for (var i = 11; i <= 15; i++) {
          expect(ledger.hasTransactionWithKey('message:300000000$i'), isTrue);
        }
        expect(ledger.integrityProblems(), isEmpty);
      },
    );

    test(
      'an incomplete message cannot borrow the next transfer\'s FT ID',
      () async {
        now = DateTime.parse('2026-11-09T16:00:00+02:00');
        final wallet = addWallet();
        final truncated = incomingBatch.first.split('FT Id:').first;
        final watcher = MessageWatcher(
          _ShowingMessages(['$truncated\n${incomingBatch[1]}']),
          payments,
        );

        await watcher.check();
        expect(ledger.balanceOf(wallet), 210000);
        expect(ledger.hasTransactionWithKey('message:30000000011'), isFalse);
        expect(ledger.hasTransactionWithKey('message:30000000012'), isTrue);
        expect(
          payments.receiveMessage(incomingBatch.first),
          MessageResult.recorded,
        );
        expect(ledger.balanceOf(wallet), 370000);
      },
    );

    test('FT ID deduplication survives restarting the database', () async {
      now = DateTime.parse('2026-11-09T16:00:00+02:00');
      final wallet = addWallet();
      await MessageWatcher(
        _ShowingMessages([incomingBatch.join('\n')]),
        payments,
      ).check();
      database.reopen();
      final reopenedLedger = Ledger(database.db, now: () => now);
      final reopenedPayments = PaymentOrchestrator(
        database.db,
        reopenedLedger,
        RailRegistry([UssdRail(_Dialer())]),
        now: () => now,
      );

      await MessageWatcher(
        _ShowingMessages(incomingBatch),
        reopenedPayments,
      ).check();
      expect(reopenedLedger.balanceOf(wallet), 790000);
      expect(
        reopenedLedger.activities().where(
          (item) => item.type == TransactionType.income,
        ),
        hasLength(5),
      );
    });

    test('adds to the wallet, with who sent it', () {
      final wallet = addWallet();

      expect(
        payments.receiveMessage(receivedFromSomeone()),
        MessageResult.recorded,
      );

      expect(ledger.balanceOf(wallet), 55000);
      final item = ledger.activities().first;
      expect(item.type, TransactionType.income);
      expect(item.counterpartyName, 'SOME ONE');
      expect(item.evidence, TransactionEvidence.confirmedByMessage);
    });

    test('tells the screens', () {
      addWallet();
      final before = payments.settledByMessage.value;

      payments.receiveMessage(receivedFromSomeone());

      expect(payments.settledByMessage.value, before + 1);
    });

    test('reading it again doesn\'t count it twice', () {
      final wallet = addWallet();

      payments.receiveMessage(receivedFromSomeone());
      expect(
        payments.receiveMessage(receivedFromSomeone()),
        MessageResult.duplicate,
      );

      expect(ledger.balanceOf(wallet), 55000);
    });

    test('two people sending the same amount both count', () {
      final wallet = addWallet();

      payments.receiveMessage(receivedFromSomeone());
      payments.receiveMessage(receivedFromSomeone(id: '30000000009'));

      expect(ledger.balanceOf(wallet), 60000);
    });

    test('with no wallet in tunga, nothing happens', () {
      final bank = addBank();

      expect(
        payments.receiveMessage(receivedFromSomeone()),
        MessageResult.needsPerson,
      );
      expect(ledger.balanceOf(bank), 200000);
    });

    test('before the account was added, it\'s already in the balance', () {
      now = DateTime.parse('2026-11-06T16:00:00+02:00');
      final wallet = addWallet();

      expect(
        payments.receiveMessage(receivedFromSomeone()),
        MessageResult.needsPerson,
      );
      expect(ledger.balanceOf(wallet), 50000);
    });

    test('the same amount entered by hand isn\'t counted again', () {
      final wallet = addWallet();
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'by-hand',
        occurredAt: DateTime.parse('2026-11-06T15:18:00+02:00'),
      );

      expect(
        payments.receiveMessage(receivedFromSomeone()),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(wallet), 55000);
    });
  });

  group('from your bank to your MoMo', () {
    test('grouped bank and wallet messages still make one transfer', () async {
      final wallet = addWallet();
      final bank = addBank();
      final watcher = MessageWatcher(
        _ShowingMessages(['${bankToMoMo()}\n${received()}']),
        payments,
      );

      await watcher.check();
      await watcher.check();
      expect(ledger.balanceOf(bank), 189980);
      expect(ledger.balanceOf(wallet), 60000);
      expect(
        ledger.activities().where(
          (item) => item.type == TransactionType.transfer,
        ),
        hasLength(1),
      );
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('the bank\'s message, then M-Money\'s, make one transfer', () {
      final wallet = addWallet();
      final bank = addBank();

      expect(payments.receiveMessage(bankToMoMo()), MessageResult.recorded);
      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(wallet), 60000);

      expect(payments.receiveMessage(received()), MessageResult.duplicate);
      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(wallet), 60000);
      expect(ledger.activities().first.type, TransactionType.transfer);
    });

    test('M-Money\'s, then the bank\'s, end up the same', () {
      final wallet = addWallet();
      final bank = addBank();

      payments.receiveMessage(received());
      expect(ledger.balanceOf(bank), 190000);
      expect(ledger.balanceOf(wallet), 60000);

      expect(payments.receiveMessage(bankToMoMo()), MessageResult.recorded);
      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(wallet), 60000);
    });

    test('net worth only drops by the bank\'s charge', () {
      addWallet();
      addBank();
      final before = ledger.netWorth()['RWF']!;

      payments.receiveMessage(bankToMoMo());
      payments.receiveMessage(received());

      expect(ledger.netWorth()['RWF'], before - 20);
    });

    test('with only the wallet in tunga, it\'s money received', () {
      final wallet = addWallet();

      expect(payments.receiveMessage(bankToMoMo()), MessageResult.needsPerson);
      expect(payments.receiveMessage(received()), MessageResult.recorded);

      expect(ledger.balanceOf(wallet), 60000);
    });

    test('with only the bank in tunga, it\'s money sent', () {
      final bank = addBank();

      payments.receiveMessage(bankToMoMo());
      expect(payments.receiveMessage(received()), MessageResult.needsPerson);

      expect(ledger.balanceOf(bank), 200000 - 10020);
    });

    test('a wallet with no number saved still ends up right', () {
      final wallet = addWallet(digits: null);
      final bank = addBank();

      payments.receiveMessage(bankToMoMo());
      payments.receiveMessage(received());

      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(wallet), 60000);
    });

    test('a bank account with another number isn\'t touched', () {
      final bank = addBank(digits: '9999');

      expect(payments.receiveMessage(bankToMoMo()), MessageResult.needsPerson);

      expect(ledger.balanceOf(bank), 200000);
    });
  });

  group('eKash between your bank and your accounts elsewhere', () {
    // A made-up account at another bank, in the bank's eKash format.
    String ekash({required String credited, required String debited}) =>
        'TRANSFER - EKASH Beneficiary: TEST PERSON Credited account: '
        '$credited Debited account: $debited Amount:RWF 10000.00 '
        'Transaction Charge:RWF 20 Event #:FTCM0000TEST01 Status: COMPLETED '
        'Date: 2026-11-06 15:19:25.764 Channel:MOBILE Available '
        'Balance:RWF 189,980 For enquiry call BK:0000/0000';

    String addOtherBank({TrackedAccountType type = TrackedAccountType.bank}) =>
        ledger.createAccount(
          name: 'Other bank',
          type: type,
          institution: 'Test Bank',
          maskedIdentifier: '4321',
          openingBalanceMinor: 30000,
        );

    test('sent to your account at another bank, it lands there too', () {
      final bank = addBank();
      final other = addOtherBank();

      expect(
        payments.receiveMessage(
          ekash(credited: '4000004321', debited: '100000005678'),
        ),
        MessageResult.recorded,
      );

      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(other), 40000);
      expect(ledger.activities().first.type, TransactionType.transfer);
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('sent to your Airtel Money number, it lands in that wallet', () {
      final bank = addBank();
      final airtel = ledger.createAccount(
        name: 'Airtel',
        type: TrackedAccountType.mobileWallet,
        institution: 'Airtel Money',
        maskedIdentifier: '9876',
        openingBalanceMinor: 5000,
      );

      payments.receiveMessage(
        ekash(credited: '0731239876', debited: '100000005678'),
      );

      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(airtel), 15000);
    });

    test('from your account at another bank, it comes into this one', () {
      final bank = addBank();
      final other = addOtherBank();

      expect(
        payments.receiveMessage(
          ekash(credited: '100000005678', debited: '4000004321'),
        ),
        MessageResult.recorded,
      );

      // The charge was the other bank's, not this account's.
      expect(ledger.balanceOf(bank), 210000);
      expect(ledger.balanceOf(other), 20000);
      expect(ledger.activities().first.type, TransactionType.transfer);
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('from someone else\'s bank account, it\'s money received', () {
      final bank = addBank();

      payments.receiveMessage(
        ekash(credited: '100000005678', debited: '4000009999'),
      );

      expect(ledger.balanceOf(bank), 210000);
    });

    test('a card ending in the same digits isn\'t credited', () {
      final bank = addBank();
      final card = addOtherBank(type: TrackedAccountType.prepaidCard);

      payments.receiveMessage(
        ekash(credited: '4000004321', debited: '100000005678'),
      );

      expect(ledger.balanceOf(bank), 200000 - 10020);
      expect(ledger.balanceOf(card), 30000);
    });
  });

  group('I&M Bank', () {
    // Made up, in the format of I&M's real texts.
    String imText({
      String direction = 'CR',
      String amount = '1,000',
      String day = '07-11-26',
      String ref = 'EKASH 30000000001 FROM TEST PERSON',
      String balance = '15,000',
    }) =>
        'TEST PERSON ac 4000*****01 $direction by ${amount}RWF on $day at '
        'KIGALI HQ, Ref:$ref Bal=${balance}RWF';

    String addImBank() => ledger.createAccount(
      name: 'I&M',
      type: TrackedAccountType.bank,
      institution: 'I&M Bank',
      maskedIdentifier: '1001',
      openingBalanceMinor: 14050,
    );

    String bkToIm() =>
        'TRANSFER - EKASH Beneficiary: TEST PERSON Credited account: '
        '4000001001 Debited account: 100000005678 Amount:RWF 1000.00 '
        'Transaction Charge:RWF 20 Event #:FTCM0000TEST02 Status: COMPLETED '
        'Date: 2026-11-07 09:00:00.000 Channel:MOBILE Available '
        'Balance:RWF 198,980 For enquiry call BK:0000/0000';

    test('reads money in, with the text charge and the day', () {
      final movement = readMoneyMovement(imText())!;
      expect(movement.isOutgoing, isFalse);
      expect(movement.amount, 1000);
      expect(movement.fee, 50);
      expect(movement.isDayOnly, isTrue);
      expect(movement.occurredAt, DateTime.parse('2026-11-07T12:00:00+02:00'));
      expect(movement.counterpartyName, 'TEST PERSON');
      expect(movement.balanceMinor, 15000);
    });

    test('reads money out by eKash, with its charge too', () {
      final movement = readMoneyMovement(
        imText(
          direction: 'DR',
          ref: 'MB EKASH TO TEST PERSON MOMO',
          balance: '13,930',
        ),
      )!;
      expect(movement.isOutgoing, isTrue);
      expect(movement.fee, 70);
      expect(movement.counterpartyName, 'TEST PERSON');
    });

    // Made up, in the format of I&M's text after paying a merchant.
    String imMerchant({String code = '23003004'}) => imText(
      direction: 'DR',
      amount: '800',
      ref: 'EKASH IMBOB20261107TRW000001/$code FROM TEST',
      balance: '13,180',
    );

    test('reads a merchant paid from the account by its code', () {
      final movement = readMoneyMovement(imMerchant())!;
      expect(movement.isOutgoing, isTrue);
      expect(movement.isMerchant, isTrue);
      expect(movement.counterpartyNumber, '23003004');
      // FROM names the account holder, not who was paid.
      expect(movement.counterpartyName, isNull);
      expect(movement.amount, 800);
      expect(movement.fee, 70);
    });

    test('money out never takes the holder after FROM as who was paid', () {
      final movement = readMoneyMovement(
        imText(direction: 'DR', ref: 'SOMETHING FROM TEST PERSON'),
      )!;
      expect(movement.counterpartyName, isNull);
      expect(movement.isMerchant, isFalse);
    });

    test('a merchant payment is spending, shown by its code', () {
      final im = addImBank();
      // Ends like the merchant code, which must not make it a transfer.
      final bank = addBank(digits: '3004');

      expect(payments.receiveMessage(imMerchant()), MessageResult.recorded);

      expect(ledger.balanceOf(im), 13180);
      expect(ledger.balanceOf(bank), 200000);
      final item = ledger.activities().first;
      expect(item.type, TransactionType.payment);
      expect(item.counterpartyIdentifier, '23003004');
      expect(itemTitle(item), '23003004');
    });

    test('a saved merchant with the code is linked and named', () {
      addImBank();
      final shop = ledger.beneficiaries.add(
        name: 'Corner Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '23003004',
      );

      payments.receiveMessage(imMerchant());

      final item = ledger.activities().first;
      expect(itemTitle(item), 'Corner Shop');
      expect(
        database.db.select(
          'SELECT beneficiary_id FROM transactions WHERE id = ?',
          [item.id],
        ).single['beneficiary_id'],
        shop,
      );
    });

    test('a saved merchant with another code isn\'t linked', () {
      addImBank();
      ledger.beneficiaries.add(
        name: 'Corner Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '23003005',
      );

      payments.receiveMessage(imMerchant());

      expect(itemTitle(ledger.activities().first), '23003004');
    });

    test('money in and out land on the I&M account, as its balance says', () {
      final im = addImBank();

      expect(payments.receiveMessage(imText()), MessageResult.recorded);
      expect(ledger.balanceOf(im), 15000);

      payments.receiveMessage(
        imText(
          direction: 'DR',
          ref: 'MB EKASH TO TEST PERSON MOMO',
          balance: '13,930',
        ),
      );
      expect(ledger.balanceOf(im), 13930);
    });

    test('the same text twice counts once', () {
      final im = addImBank();

      payments.receiveMessage(imText());
      expect(payments.receiveMessage(imText()), MessageResult.duplicate);

      expect(ledger.balanceOf(im), 15000);
    });

    test('BK\'s eKash text, then I&M\'s, make one transfer', () {
      final bank = addBank();
      final im = addImBank();

      payments.receiveMessage(bkToIm());
      payments.receiveMessage(imText());

      expect(ledger.balanceOf(bank), 200000 - 1020);
      expect(ledger.balanceOf(im), 15000);
      expect(
        ledger.activities().where(
          (item) => item.type == TransactionType.transfer,
        ),
        hasLength(1),
      );
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('I&M\'s text, then BK\'s, end up the same', () {
      final bank = addBank();
      final im = addImBank();

      payments.receiveMessage(imText());
      payments.receiveMessage(bkToIm());

      expect(ledger.balanceOf(bank), 200000 - 1020);
      expect(ledger.balanceOf(im), 15000);
    });

    String momoFromIm() =>
        'You have received 1000 RWF from TEST PERSON (*********915) on your '
        'mobile money account at 2026-11-07 10:05:38. Message from '
        'Sender:TEST PERSON,AcctId:XXXXXXXX001,FSP:IM Bank. Your new '
        'balance:51000 RWF. Financial Transaction Id: 30000000003.';
    String imToMomo() => imText(
      direction: 'DR',
      ref: 'MB EKASH TO TEST PERSON MOMO',
      balance: '12,980',
    );

    test('MoMo\'s text, then I&M\'s, make one transfer', () {
      final wallet = addWallet();
      final im = addImBank();

      expect(payments.receiveMessage(momoFromIm()), MessageResult.recorded);
      expect(ledger.balanceOf(wallet), 51000);
      expect(ledger.balanceOf(im), 13050);

      payments.receiveMessage(imToMomo());
      expect(ledger.balanceOf(wallet), 51000);
      expect(ledger.balanceOf(im), 12980);
      expect(
        ledger.activities().where(
          (item) => item.type == TransactionType.transfer,
        ),
        hasLength(1),
      );
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('I&M\'s text, then MoMo\'s, end up the same', () {
      final wallet = addWallet();
      final im = addImBank();

      payments.receiveMessage(imToMomo());
      payments.receiveMessage(momoFromIm());

      expect(ledger.balanceOf(wallet), 51000);
      expect(ledger.balanceOf(im), 12980);
    });

    test('an I&M account with other last digits isn\'t touched', () {
      final wallet = addWallet();
      final im = ledger.createAccount(
        name: 'I&M',
        type: TrackedAccountType.bank,
        institution: 'I&M Bank',
        maskedIdentifier: '2002',
        openingBalanceMinor: 14050,
      );

      payments.receiveMessage(momoFromIm());

      expect(ledger.balanceOf(wallet), 51000);
      expect(ledger.balanceOf(im), 14050);
    });

    String mtnToIm() =>
        'TransactionId: 30000000001 Your payment of 1000 RWF to TEST PERSON at '
        'IMBANK with token and ET Id:  SUCCESSFUL at '
        '2026-11-07T09:58:30.736+02:00.Fee: 20 RWF. Balance 48980 RWF.';

    List<TransactionType> moved() => [
      for (final item in ledger.activities())
        if (item.type != TransactionType.openingBalance) item.type,
    ];

    test(
      'MoMo\'s payment, then I&M\'s deposit quoting it, are one transfer',
      () {
        final wallet = addWallet();
        final im = addImBank();

        payments.receiveMessage(mtnToIm());
        expect(moved(), [TransactionType.payment]);

        expect(payments.receiveMessage(imText()), MessageResult.recorded);
        expect(ledger.balanceOf(wallet), 48980);
        expect(ledger.balanceOf(im), 15000);
        expect(
          moved(),
          unorderedEquals([TransactionType.transfer, TransactionType.fee]),
        );
        // MoMo's text gave the time; I&M's only the day.
        expect(
          ledger
              .activities()
              .firstWhere((item) => item.type == TransactionType.transfer)
              .occurredAt,
          DateTime.parse('2026-11-07T09:58:30.736+02:00'),
        );
        expect(ledger.integrityProblems(), isEmpty);

        expect(payments.receiveMessage(imText()), MessageResult.duplicate);
        expect(payments.receiveMessage(mtnToIm()), MessageResult.duplicate);
        expect(ledger.balanceOf(im), 15000);
      },
    );

    test('I&M\'s deposit, then MoMo\'s payment, are one transfer too', () {
      final wallet = addWallet();
      final im = addImBank();

      payments.receiveMessage(imText());
      expect(payments.receiveMessage(mtnToIm()), MessageResult.recorded);

      expect(ledger.balanceOf(wallet), 48980);
      expect(ledger.balanceOf(im), 15000);
      expect(
        moved(),
        unorderedEquals([TransactionType.transfer, TransactionType.fee]),
      );
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('BK\'s event number pairs them with no I&M digits saved', () {
      final bank = addBank();
      final im = ledger.createAccount(
        name: 'I&M',
        type: TrackedAccountType.bank,
        institution: 'I&M Bank',
        openingBalanceMinor: 14050,
      );

      payments.receiveMessage(
        imText(ref: 'EKASH FTCM0000TEST02 FROM TEST PERSON'),
      );
      payments.receiveMessage(bkToIm());

      expect(ledger.balanceOf(bank), 200000 - 1020);
      expect(ledger.balanceOf(im), 15000);
      expect(
        moved(),
        unorderedEquals([TransactionType.transfer, TransactionType.fee]),
      );
    });

    test('once reviewed, the first text\'s payment is left as it is', () {
      final wallet = addWallet();
      final im = addImBank();

      payments.receiveMessage(mtnToIm());
      ledger.confirmFromMessage(ledger.activities().first.id);
      payments.receiveMessage(imText());

      expect(ledger.balanceOf(wallet), 48980);
      expect(ledger.balanceOf(im), 15000);
      expect(
        moved(),
        unorderedEquals([TransactionType.payment, TransactionType.income]),
      );
    });

    test('with no I&M account in tunga, nothing happens', () {
      final bank = addBank();

      expect(payments.receiveMessage(imText()), MessageResult.needsPerson);

      expect(ledger.balanceOf(bank), 200000);
    });
  });

  group('from your MoMo to your bank, outside tunga', () {
    test('MTN\'s payment, then the bank\'s, become one transfer', () {
      addWallet();
      addBank();

      payments.receiveMessage(mtnToBank());
      payments.receiveMessage(moMoToBank());

      expect(
        [
          for (final item in ledger.activities())
            if (item.type != TransactionType.openingBalance) item.type,
        ],
        [TransactionType.transfer],
      );
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('the bank\'s message, then MTN\'s, make one transfer', () {
      final wallet = addWallet();
      final bank = addBank();

      payments.receiveMessage(moMoToBank());
      expect(ledger.balanceOf(bank), 210000);
      expect(ledger.balanceOf(wallet), 40000);

      payments.receiveMessage(mtnToBank());
      expect(ledger.balanceOf(bank), 210000);
      expect(ledger.balanceOf(wallet), 40000 - 20);
    });

    test('MTN\'s, then the bank\'s, end up the same', () {
      final wallet = addWallet();
      final bank = addBank();

      payments.receiveMessage(mtnToBank());
      expect(ledger.balanceOf(wallet), 40000 - 20);
      expect(ledger.balanceOf(bank), 200000);

      payments.receiveMessage(moMoToBank());
      expect(ledger.balanceOf(wallet), 40000 - 20);
      expect(ledger.balanceOf(bank), 210000);
    });
  });

  group('a merchant paid outside tunga', () {
    const paid =
        'TxId:50000000002*S*Your payment of 4,800 RWF to TEST SHOP Limited '
        '1234567 was completed at 2026-11-06 15:37:47.  Balance: 27,390 RWF. '
        'Fee 0 RWF.*EN#.';

    test('comes off the wallet, with the merchant\'s name and code', () {
      final wallet = addWallet();

      expect(payments.receiveMessage(paid), MessageResult.recorded);

      expect(ledger.balanceOf(wallet), 50000 - 4800);
      final item = ledger.activities().first;
      expect(item.counterpartyName, 'TEST SHOP Limited');
      expect(item.evidence, TransactionEvidence.confirmedByMessage);
    });

    test('reading it again doesn\'t count it twice', () {
      final wallet = addWallet();

      payments.receiveMessage(paid);
      expect(payments.receiveMessage(paid), MessageResult.duplicate);

      expect(ledger.balanceOf(wallet), 50000 - 4800);
    });
  });

  group('accepting a company\'s request to pay', () {
    String request({
      int amount = 10700,
      int fee = 0,
      String id = '60000000001',
    }) =>
        '*164*S*Y\'ello, A transaction of $amount RWF by TEST COMPANY KPAY was '
        'completed at 2026-11-06 15:02:17. Balance:2570 RWF. Fee  $fee RWF. '
        'FT Id: $id. ET  Id: E00000000KPY0000000000.*EN#';

    test('reads the amount, company, time and fee', () {
      final movement = readMoneyMovement(request(fee: 15))!;

      expect(movement.isOutgoing, isTrue);
      expect(movement.isFromBank, isFalse);
      expect(movement.amount, 10700);
      expect(movement.fee, 15);
      expect(movement.counterpartyName, 'TEST COMPANY KPAY');
      expect(movement.counterpartyNumber, isNull);
      expect(movement.reference, '60000000001');
      expect(movement.occurredAt.toUtc(), DateTime.utc(2026, 11, 6, 13, 2, 17));
    });

    test('reads it with a curly apostrophe too', () {
      expect(
        readMoneyMovement(request().replaceFirst("Y'ello", 'Y’ello')),
        isNotNull,
      );
    });

    test('comes off the wallet, with the company\'s name', () {
      final wallet = addWallet();

      expect(payments.receiveMessage(request()), MessageResult.recorded);

      expect(ledger.balanceOf(wallet), 50000 - 10700);
      final item = ledger.activities().first;
      expect(item.type, TransactionType.payment);
      expect(item.counterpartyName, 'TEST COMPANY KPAY');
      expect(item.evidence, TransactionEvidence.confirmedByMessage);
    });

    test('takes the fee too, when there is one', () {
      final wallet = addWallet();

      payments.receiveMessage(request(fee: 15));

      expect(ledger.balanceOf(wallet), 50000 - 10715);
    });

    test('reading it again doesn\'t count it twice', () {
      final wallet = addWallet();

      payments.receiveMessage(request());
      expect(payments.receiveMessage(request()), MessageResult.duplicate);

      expect(ledger.balanceOf(wallet), 50000 - 10700);
    });

    test('two requests for the same amount both count', () {
      final wallet = addWallet();

      payments.receiveMessage(request());
      payments.receiveMessage(request(id: '60000000002'));

      expect(ledger.balanceOf(wallet), 50000 - 21400);
    });

    test('it can\'t settle a waiting payment for the same amount', () async {
      final wallet = addWallet();
      final waiting = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: '250788999999',
          amountMinor: 10700,
        ),
        clientKey: 'waiting',
      );
      await payments.send(waiting.id);

      expect(payments.receiveMessage(request()), MessageResult.recorded);

      expect(payments.get(waiting.id).status.isPosted, isFalse);
    });

    test('with no wallet in tunga, nothing happens', () {
      expect(payments.receiveMessage(request()), MessageResult.needsPerson);
    });
  });

  group('airtime bought outside tunga', () {
    const bought =
        '*162*TxId:70000000002*S*Your payment of 1000 RWF to Airtime with token '
        ' and ET Id: 70000000002 was completed at 2026-11-06 15:38:52. Fee 0 '
        'RWF. Balance: 550 RWF . Message: - -. *EN#';

    test('comes off the wallet, under airtime', () {
      final wallet = addWallet();

      expect(payments.receiveMessage(bought), MessageResult.recorded);

      expect(ledger.balanceOf(wallet), 50000 - 1000);
      final item = ledger.activities().first;
      expect(item.counterpartyName, 'Airtime');
      expect(item.categoryName, 'Airtime and internet');
      expect(item.evidence, TransactionEvidence.confirmedByMessage);
    });

    test('renaming airtime retains automatic categorisation', () {
      addWallet();
      ledger.updateCategory(
        categoryId: 'category:airtime',
        name: 'Connectivity',
        iconKey: 'airtime',
      );
      expect(payments.receiveMessage(bought), MessageResult.recorded);
      expect(ledger.activities().first.categoryId, 'category:airtime');
      expect(ledger.activities().first.categoryName, 'Connectivity');
    });

    test('archived airtime falls back to Uncategorized without losing SMS', () {
      final wallet = addWallet();
      ledger.archiveCategory('category:airtime');
      expect(payments.receiveMessage(bought), MessageResult.recorded);
      expect(
        ledger.activities().first.categoryId,
        'category:uncategorized_expense',
      );
      expect(ledger.balanceOf(wallet), 49000);
    });

    test('reading it again doesn\'t count it twice', () {
      final wallet = addWallet();

      payments.receiveMessage(bought);
      expect(payments.receiveMessage(bought), MessageResult.duplicate);

      expect(ledger.balanceOf(wallet), 50000 - 1000);
    });
  });

  group('money sent outside tunga', () {
    test('comes off the wallet with its fee, and who it went to', () {
      final wallet = addWallet();

      expect(payments.receiveMessage(mtnToMoMo()), MessageResult.recorded);

      expect(ledger.balanceOf(wallet), 50000 - 520);
      expect(ledger.activities().first.counterpartyName, 'Test PERSON');
    });
  });

  group('alongside a payment in tunga', () {
    Future<PaymentIntent> pay(String wallet, {String? number}) async {
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: number ?? '250788999999',
          amountMinor: 500,
          knownFeeMinor: 20,
        ),
        clientKey: 'alongside-$number',
      );
      return payments.send(intent.id);
    }

    test('its message settles it, and isn\'t recorded separately', () async {
      final wallet = addWallet();
      final intent = await pay(wallet);

      expect(payments.receiveMessage(mtnToMoMo()), MessageResult.applied);

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(ledger.balanceOf(wallet), 50000 - 520);
    });

    test('after you answered yourself, it isn\'t counted again', () async {
      final wallet = addWallet();
      final intent = await pay(wallet);
      payments.reportCompleted(intent.id);

      payments.receiveMessage(mtnToMoMo());

      expect(ledger.balanceOf(wallet), 50000 - 520);
    });

    test('a message that could be the same payment started again settles '
        'the latest', () async {
      final wallet = addWallet();
      final first = await pay(wallet);
      now = now.add(const Duration(seconds: 5));
      final second = await pay(wallet, number: '250788999999');
      final third = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: '250788999999',
          amountMinor: 500,
        ),
        clientKey: 'third',
      );
      await payments.send(third.id);

      expect(payments.receiveMessage(mtnToMoMo()), MessageResult.applied);

      expect(ledger.balanceOf(wallet), 50000 - 520);
      expect(payments.get(first.id).status.isPosted, isFalse);
      expect(payments.get(second.id).status.isPosted, isFalse);
      expect(payments.get(third.id).status, PaymentStatus.confirmedByMessage);
    });

    test('rereading a settled payment\'s message does nothing', () async {
      final wallet = addWallet();
      await pay(wallet);

      payments.receiveMessage(mtnToMoMo());
      expect(payments.receiveMessage(mtnToMoMo()), MessageResult.duplicate);

      expect(ledger.balanceOf(wallet), 50000 - 520);
    });
  });

  group('texts that arrive one at a time', () {
    bool flagged(String reference) => ledger
        .activityItem(ledger.transactionIdForKey('message:$reference')!)
        .needsReview;

    test('a text whose balance follows the one before is confirmed', () {
      addWallet();
      payments.receiveMessage(incomingBatch[0]);
      payments.receiveMessage(incomingBatch[1]);

      // Nothing to check the first against; the second follows on from it.
      expect(flagged('30000000011'), isTrue);
      expect(flagged('30000000012'), isFalse);
    });

    test('a text whose balance doesn\'t follow stays to confirm', () {
      addWallet();
      payments.receiveMessage(incomingBatch[0]);
      payments.receiveMessage(
        'You have received 900000 RWF from TEST SENDER (*********111) at '
        '2026-11-09 16:01:50. Balance:999999 RWF. FT Id: 30000000099',
      );
      payments.receiveMessage(incomingBatch[1]);

      expect(flagged('30000000099'), isTrue);
      // The real one still follows on from the last real balance.
      expect(flagged('30000000012'), isFalse);
    });

    test('the same text seen twice moves the chain once', () {
      addWallet();
      payments.receiveMessage(incomingBatch[0]);
      payments.receiveMessage(incomingBatch[0]);
      payments.receiveMessage(incomingBatch[1]);

      expect(flagged('30000000012'), isFalse);
    });

    test('the chain is kept between launches', () {
      final wallet = addWallet();
      payments.receiveMessage(incomingBatch[0]);
      expect(ledger.textBalance(wallet)?.latestMinor, 194400);

      final reopened = PaymentOrchestrator(
        database.db,
        Ledger(database.db, now: () => now),
        RailRegistry([UssdRail(_Dialer())]),
        now: () => now,
      );
      reopened.receiveMessage(incomingBatch[1]);
      expect(flagged('30000000012'), isFalse);
    });
  });

  group('a text about an account tunga doesn\'t track', () {
    // Made up, in BK's format.
    String alert(String ref, String verb, String amount, String balance) =>
        'Dear TEST PERSON, your account ********9012 has been $verb '
        'RWF$amount. Ref: $ref on 06-11-2026 18:00:00. Txn Description: '
        'Test . Txn Charge: RWF0. Notification Charge: RWF0. Available '
        'Balance: RWF$balance. For inquiries call BK: 250700000000.';

    test('offers to add it, with its latest balance', () {
      addWallet();
      addBank();
      payments.receiveMessage(
        alert('FT00000TEST41', 'credited', '1,000', '6,000'),
      );
      payments.receiveMessage(
        alert('FT00000TEST42', 'debited', '500', '5,500'),
      );
      payments.receiveMessage(
        alert('FT00000TEST43', 'debited', '500', '5,000'),
      );

      final found = newAccountAlerts(ledger).single;
      expect(found.suggestedName, 'BK 9012');
      expect(found.balanceMinor, 5000);
      expect(found.texts, 3);
      expect(found.isTrusted, isTrue);
    });

    test('accounts tunga tracks aren\'t offered', () {
      addWallet();
      addBank();
      payments.receiveMessage(receivedFromSomeone());

      expect(newAccountAlerts(ledger), isEmpty);
    });

    test('once added or turned down, it isn\'t offered any more', () {
      payments.receiveMessage(
        alert('FT00000TEST41', 'credited', '1,000', '6,000'),
      );
      payments.receiveMessage(receivedFromSomeone());
      expect(newAccountAlerts(ledger).map((found) => found.key), [
        'momo',
        'bk:9012',
      ]);

      ledger.skipFoundAccounts(['momo']);
      addBank(digits: '9012');
      expect(newAccountAlerts(ledger), isEmpty);
    });
  });

  group('card texts', () {
    // Made up, in BKCardalert's format.
    String purchase({
      String paid = 'EUR49',
      String time = '16:02',
      String available = 'RWF136 757',
    }) =>
        'TEST,$paid Purchase approved with **1234 at Dublin on $time '
        '06.11.26.Avail Bal $available.Queries?Call +250700000000.';

    String addCard() => ledger.createAccount(
      name: 'BK card',
      type: TrackedAccountType.creditCard,
      institution: 'Bank of Kigali',
      maskedIdentifier: '1234',
      openingBalanceMinor: 0,
      creditLimitMinor: 300000,
    );

    test('reading a purchase', () {
      final movement = readMoneyMovement(purchase())!;

      expect(movement.isOutgoing, isTrue);
      expect(movement.currency, 'EUR');
      expect(movement.amount, 4900);
      expect(movement.ownNumber, '1234');
      expect(movement.counterpartyName, 'Dublin');
      expect(movement.occurredAt, DateTime.parse('2026-11-06T16:02:00+02:00'));
      expect(movement.balanceMinor, 136757);
      expect(movement.balanceCurrency, 'RWF');
    });

    test('reading a mail or phone order, such as an online payment', () {
      final movement = readMoneyMovement(
        'TEST,USD20 Mail/phone Order approved with **1234 at MOUNTAIN VIEW on '
        '15:40 27.11.26.Avail Bal RWF376 491.Queries?Call +250700000000.',
      )!;

      expect(movement.isOutgoing, isTrue);
      expect(movement.currency, 'USD');
      expect(movement.amount, 2000);
      expect(movement.ownNumber, '1234');
      expect(movement.counterpartyName, 'MOUNTAIN VIEW');
      expect(movement.occurredAt, DateTime.parse('2026-11-27T15:40:00+02:00'));
      expect(movement.balanceMinor, 376491);
      expect(movement.balanceCurrency, 'RWF');
    });

    test('money put back on the card is not read as spending', () {
      expect(
        readMoneyMovement(
          'TEST,USD20 Refund approved with **1234 at MOUNTAIN VIEW on '
          '15:40 27.11.26.Avail Bal RWF376 491.Queries?Call +250700000000.',
        ),
        isNull,
      );
    });

    test('a purchase in francs is what the card owes', () {
      final card = addCard();

      expect(
        payments.receiveMessage(purchase(paid: 'RWF5 000')),
        MessageResult.recorded,
      );
      expect(ledger.balanceOf(card).abs(), 5000);
      expect(
        payments.receiveMessage(purchase(paid: 'RWF5 000')),
        MessageResult.duplicate,
      );
    });

    test('notification-only capture records a card purchase once', () async {
      final card = addCard();
      final before = ledger.activities(accountId: card).length;
      final messages = _ShowingMessages([purchase(paid: 'RWF5 000')]);
      // This source has notification access only, with no SmsInbox/history.
      expect(messages, isNot(isA<SmsInbox>()));
      final watcher = MessageWatcher(messages, payments);

      await watcher.check();
      await watcher.check();

      expect(ledger.balanceOf(card).abs(), 5000);
      expect(ledger.activities(accountId: card), hasLength(before + 1));
      final recorded = ledger.activities(accountId: card).first;
      expect(recorded.origin, TransactionOrigin.imported);
      expect(recorded.counterpartyName, 'Dublin');
      expect(recorded.needsReview, isTrue);
      expect(ledger.integrityProblems(), isEmpty);
    });

    for (final notifications in [false, true]) {
      test(
        'BKCardalert SMS catch-up records once, notifications=$notifications',
        () async {
          final card = addCard();
          final before = ledger.activities(accountId: card).length;
          final body = purchase(paid: 'RWF5 000');
          final messages = FakeMessageSource()
            ..smsAllowed = true
            ..access = notifications
            ..showing = [body]
            ..unread = [
              SmsText(
                sender: 'BKCardalert',
                body: body,
                receivedAt: DateTime.parse('2026-11-06T16:02:00+02:00'),
              ),
            ];
          final watcher = MessageWatcher(messages, payments);

          await watcher.check();
          expect(messages.smsAcknowledgements, 1);
          expect(messages.unread, isEmpty);
          await watcher.check();

          expect(ledger.balanceOf(card).abs(), 5000);
          expect(ledger.activities(accountId: card), hasLength(before + 1));
          expect(ledger.integrityProblems(), isEmpty);
        },
      );
    }

    void eurAt(String rate) => ledger.rates.save(
      provider: 'Test',
      base: 'EUR',
      effectiveAt: DateTime.utc(2026, 11, 6, 6),
      rates: {'RWF': rate},
    );

    test('abroad, it\'s how far the available balance fell', () {
      final card = addCard();
      eurAt('1600');
      payments.receiveMessage(
        purchase(paid: 'RWF5 000', time: '16:00', available: 'RWF215 000'),
      );

      payments.receiveMessage(purchase(available: 'RWF136 757'));

      // 78,243 is within 15% of 78,400 at the published rate: the bank's own.
      expect(ledger.balanceOf(card).abs(), 5000 + 78243);
      final item = ledger.activities(accountId: card).first;
      expect(item.description, 'EUR 49.00');
      expect(item.counterpartyName, 'Dublin');
      expect(item.conversion!.original, const Money(4900, 'EUR'));
      expect(item.conversion!.settled, const Money(78243, 'RWF'));
      expect(item.conversion!.kind, RateKind.actual);
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('a fall that takes in more than this purchase isn\'t taken', () {
      final card = addCard();
      eurAt('1650');
      payments.receiveMessage(
        purchase(paid: 'RWF5 000', time: '16:00', available: 'RWF415 065'),
      );

      // About twice what EUR 49 costs: something else left the card too.
      payments.receiveMessage(purchase(available: 'RWF256 950'));

      final conversion = ledger.activities(accountId: card).first.conversion!;
      expect(conversion.settled, const Money(80850, 'RWF'));
      expect(conversion.kind, RateKind.reference);
      expect(ledger.balanceOf(card).abs(), 5000 + 80850);
    });

    test('with no rate to check the fall against, it\'s an estimate', () {
      final card = addCard();
      payments.receiveMessage(
        purchase(paid: 'RWF5 000', time: '16:00', available: 'RWF215 000'),
      );

      payments.receiveMessage(purchase(available: 'RWF136 757'));

      final conversion = ledger.activities(accountId: card).first.conversion!;
      expect(conversion.settled, const Money(78243, 'RWF'));
      expect(conversion.kind, RateKind.reference);
    });

    test('abroad with no text before, it\'s worked out from the rate', () {
      final card = addCard();
      ledger.rates.save(
        provider: 'Test',
        base: 'EUR',
        effectiveAt: DateTime.utc(2026, 11, 6, 6),
        rates: {'RWF': '1600'},
      );

      payments.receiveMessage(purchase());

      expect(ledger.balanceOf(card).abs(), 78400);
      final conversion = ledger.activities(accountId: card).first.conversion!;
      expect(conversion.original, const Money(4900, 'EUR'));
      expect(conversion.kind, RateKind.reference);
    });

    test('a purchase in the card\'s currency has no conversion', () {
      final card = addCard();
      payments.receiveMessage(purchase(paid: 'RWF5 000'));

      expect(ledger.activities(accountId: card).first.conversion, isNull);
      expect(ledger.keepCardCurrencies(), 0);
    });

    group('recorded before what it was paid in was kept', () {
      late String card;

      String record({
        String key = 'message:card-1234-2026-11-06T14:02:00.000Z-USD-2000',
        int amount = 29000,
      }) => ledger.recordFromMessage(
        fromAccountId: card,
        amountMinor: amount,
        feeAccountId: card,
        idempotencyKey: key,
        occurredAt: DateTime.utc(2026, 11, 6, 14, 2),
        counterpartyName: 'Dublin',
        description: 'USD 20.00',
        needsReview: true,
      );

      setUp(() {
        card = addCard();
        now = DateTime.utc(2026, 11, 6, 14, 5);
        ledger.rates.save(
          provider: 'Test',
          base: 'USD',
          effectiveAt: DateTime.utc(2026, 11, 6, 6),
          rates: {'RWF': '1450'},
        );
      });

      test('it\'s filled in once, and nothing moves', () {
        final id = record(amount: 29410);
        final before = ledger.balanceOf(card);

        expect(ledger.keepCardCurrencies(), 1);
        expect(ledger.keepCardCurrencies(), 0);

        final conversion = ledger.activityItem(id).conversion!;
        expect(conversion.original, const Money(2000, 'USD'));
        expect(conversion.settled, const Money(29410, 'RWF'));
        expect(conversion.kind, RateKind.actual);
        expect(ledger.balanceOf(card), before);
        expect(ledger.integrityProblems(), isEmpty);
      });

      test('at the published rate, it was worked out from it', () {
        final id = record();
        ledger.keepCardCurrencies();
        expect(ledger.activityItem(id).conversion!.kind, RateKind.reference);
      });

      test('anything else is left alone', () {
        record(key: 'message:card-1234-2026-11-06T14:02:00.000Z-RWF-29000');
        record(key: 'message:card-1234-2026-11-06T14:02:00.000Z-XYZ-2000');
        record(key: 'message:card-USD');
        record(key: 'message:FT1-USD-2000');
        ledger.recordManualPayment(
          accountId: card,
          amountMinor: 100,
          idempotencyKey: 'message:card-1234-2026-USD-2000',
        );
        expect(ledger.keepCardCurrencies(), 0);
      });
    });

    test('abroad with neither, the person records it', () {
      addCard();

      expect(payments.receiveMessage(purchase()), MessageResult.needsPerson);
    });

    test('a card isn\'t offered as a new account', () {
      payments.receiveMessage(purchase(paid: 'RWF5 000'));

      expect(newAccountAlerts(ledger), isEmpty);
    });
  });

  group('which sender confirmed it', () {
    test('each transaction names the sender ID of its message', () {
      addWallet();
      final bank = addBank();

      payments.receiveMessage(receivedFromSomeone());
      expect(ledger.activities().first.messageSender, 'M-Money');
      expect(evidenceLabel(ledger.activities().first), 'Confirmed by M-Money');

      payments.receiveMessage(
        bankToMoMo(credited: '0788000111', event: 'FT000000020'),
      );
      expect(ledger.activities(accountId: bank).first.messageSender, 'BKeBANK');

      payments.receiveMessage(
        'Dear TEST PERSON, your account ********5678 has been credited '
        'RWF7,000. Ref: FT00000TEST20 on 06-11-2026 18:00:00. Txn '
        'Description: Test . Txn Charge: RWF0. Notification Charge: RWF0. '
        'Available Balance: RWF5,000. For inquiries call BK: 250700000000.',
      );
      expect(
        evidenceLabel(ledger.activities(accountId: bank).first),
        'Confirmed by BK BANK',
      );
    });

    test('something the person recorded says so', () {
      final wallet = addWallet();
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'by-hand',
      );
      expect(evidenceLabel(ledger.activities().first), 'Recorded by you');
    });
  });

  group('one movement texted twice, two movements texted once each', () {
    // Made up, in the providers' formats.
    test('two receipts of the same amount aren\'t taken for one transfer', () {
      final wallet = addWallet();
      final bank = addBank();
      payments.receiveMessage(bankToMoMo());
      expect(payments.receiveMessage(received()), MessageResult.duplicate);

      // A second 10,000 from the bank, minutes later.
      expect(
        payments.receiveMessage(
          received(id: '30000000009', at: '2026-11-06 15:21:00'),
        ),
        MessageResult.recorded,
      );
      expect(ledger.balanceOf(wallet), 50000 + 20000);
      expect(ledger.balanceOf(bank), 200000 - 10020 - 10000);
    });

    test('the bank\'s two texts about one payment count once, fee too', () {
      final bank = addBank();
      payments.receiveMessage(
        bankToMoMo(credited: '0788000111', event: 'FT000000010'),
      );
      expect(ledger.balanceOf(bank), 200000 - 10020);

      expect(
        payments.receiveMessage(
          'Dear TEST PERSON, your account ********5678 has been debited '
          'RWF10,000. Ref: FT00000TEST10 on 06-11-2026 15:20:00. Txn '
          'Description: Test . Txn Charge: RWF20. Notification Charge: RWF0. '
          'Available Balance: RWF155,266. For inquiries call BK: '
          '250700000000.',
        ),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(bank), 200000 - 10020);
    });

    test('a bill paid to a phone number isn\'t money into the wallet', () {
      final wallet = addWallet();
      final bank = addBank();

      payments.receiveMessage(
        'Bill payment - MTN Airtime Credited A/C: 250788123783 Debited A/C: '
        '100000005678 Amount: RWF 1000.0 Transaction Charge: RWF 0 Event #: '
        'FTCM00000TESTE Status: COMPLETED Date: 11/7/26, 5:55 PM '
        'Channel:MOBILE Available Balance: RWF 99,000 For enquiry call BK: '
        '250700000000 / 4455',
      );

      expect(ledger.balanceOf(bank), 200000 - 1000);
      expect(ledger.balanceOf(wallet), 50000);
    });
  });

  group('transfers between a dollar and a franc account', () {
    late String francs;
    late String dollars;

    setUp(() {
      francs = addBank();
      dollars = ledger.createAccount(
        name: 'BK USD',
        type: TrackedAccountType.bank,
        institution: 'Bank of Kigali',
        currency: 'USD',
        maskedIdentifier: '4321',
        openingBalanceMinor: 100000,
      );
    });

    void publish(String rwfPerUsd) => ledger.rates.save(
      provider: 'Test',
      base: 'USD',
      effectiveAt: DateTime.utc(2026, 11, 7, 6),
      rates: {'RWF': rwfPerUsd},
    );

    // Made up, in BKeBANK's and BK BANK's formats.
    String transfer({String amount = 'USD 300', String charge = 'USD 0'}) =>
        'TRANSFER - Bank of Kigali Credited account: 100000005678 Debited '
        'account: 100000004321 Amount: $amount Transaction Charge: $charge '
        'Event #: FTCM00000TESTX Status: COMPLETED Date: 11/7/26, 2:24 PM '
        'Channel:MOBILE Available Balance: USD 1.34 For enquiry call BK: '
        '250700000000 / 4455';

    String alert({
      String account = '5678',
      String change = 'credited',
      String amount = 'RWF420,000',
    }) =>
        'Dear TEST PERSON, your account ********$account has been $change '
        '$amount. Ref: FT00000TESTY on 07-11-2026 14:26:00. Txn Description: '
        'Test . Txn Charge: RWF0. Notification Charge: RWF0. Available '
        'Balance: RWF5,000. For inquiries call BK: 250700000000.';

    test('one side is worked out from the latest rate', () {
      publish('1400');

      expect(payments.receiveMessage(transfer()), MessageResult.recorded);

      expect(ledger.balanceOf(dollars), 100000 - 30000);
      expect(ledger.balanceOf(francs), 200000 + 420000);
      final item = ledger.activities().first;
      expect(item.type, TransactionType.transfer);
      expect(item.conversion!.kind, RateKind.reference);
    });

    test('the other account\'s message puts the estimate right', () {
      publish('1400');
      payments.receiveMessage(transfer());

      expect(
        payments.receiveMessage(alert(amount: 'RWF415,500')),
        MessageResult.recorded,
      );

      expect(ledger.balanceOf(francs), 200000 + 415500);
      expect(ledger.balanceOf(dollars), 100000 - 30000);
      // The same message again changes nothing.
      expect(
        payments.receiveMessage(alert(amount: 'RWF415,500')),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(francs), 200000 + 415500);
    });

    test('the dollar side\'s own alert doesn\'t count it twice', () {
      publish('1400');
      payments.receiveMessage(transfer());

      payments.receiveMessage(
        alert(account: '4321', change: 'debited', amount: 'USD300.00'),
      );

      expect(ledger.balanceOf(dollars), 100000 - 30000);
    });

    test('a transfer out of dollars, texted in francs', () {
      publish('1400');

      expect(
        payments.receiveMessage(
          transfer(amount: 'RWF 15,000', charge: 'USD 0'),
        ),
        MessageResult.recorded,
      );
      // 15,000 francs at 1,400 a dollar: $10.71.
      expect(ledger.balanceOf(francs), 200000 + 15000);
      expect(ledger.balanceOf(dollars), 100000 - 1071);

      payments.receiveMessage(
        alert(account: '4321', change: 'debited', amount: 'USD10.80'),
      );
      expect(ledger.balanceOf(dollars), 100000 - 1080);
    });

    test('with no rate yet, only the side in the message is recorded', () {
      payments.receiveMessage(transfer());

      expect(ledger.balanceOf(dollars), 100000 - 30000);
      expect(ledger.balanceOf(francs), 200000);
    });
  });

  group('more MoMo and bank formats', () {
    // All made up, in the providers' formats.
    test('a bill paid through MoMo\'s menu, water as a utility', () {
      final movement = readMoneyMovement(
        '*162*TxId:30000000001*S*Your payment of 29988 RWF to WASAC with '
        'token  and ET Id: 4000001 was completed at 2026-11-07 17:53:55. Fee '
        '300 RWF. Balance: 1709 RWF . Message: - Posted successfully. *EN#',
      )!;
      expect(movement.amount, 29988);
      expect(movement.fee, 300);
      expect(movement.counterpartyName, 'WASAC');
      expect(movement.isUtility, isTrue);
      expect(movement.reference, 'mtn-30000000001');
    });

    test('airtime is still airtime, not a bill', () {
      final movement = readMoneyMovement(
        '*162*TxId:30000000002*S*Your payment of 1000 RWF to Airtime with '
        'token  and ET Id: 1 was completed at 2026-11-07 21:38:52. Fee 0 RWF. '
        'Balance: 550 RWF .',
      )!;
      expect(movement.isAirtime, isTrue);
      expect(movement.isUtility, isFalse);
    });

    test('the water bill lands in Water', () {
      addWallet();
      payments.receiveMessage(
        '*162*TxId:30000000003*S*Your payment of 5000 RWF to WASAC with '
        'token  and ET Id: 1 was completed at 2026-11-07 17:53:55. Fee 300 '
        'RWF. Balance: 1709 RWF .',
      );
      expect(ledger.activities().first.categoryName, 'Water');
    });

    test('the electricity bill lands in Electricity', () {
      addWallet();
      payments.receiveMessage(
        '*162*TxId:30000000013*S*Your payment of 5000 RWF to EUCL Cash Power '
        'with token  and ET Id: 1 was completed at 2026-11-07 17:53:55. Fee '
        '300 RWF. Balance: 1709 RWF .',
      );
      expect(ledger.activities().first.categoryName, 'Electricity');
    });

    test('without Water, the water bill lands in Other utilities', () {
      addWallet();
      ledger.archiveCategory('category:water');
      payments.receiveMessage(
        '*162*TxId:30000000023*S*Your payment of 5000 RWF to WASAC with '
        'token  and ET Id: 1 was completed at 2026-11-07 17:53:55. Fee 300 '
        'RWF. Balance: 1709 RWF .',
      );
      expect(ledger.activities().first.categoryName, 'Other utilities');
    });

    test('a payment to a person, with no bank named', () {
      final movement = readMoneyMovement(
        'TransactionId: 31000000004 Your payment of 10000 RWF to TEST PERSON '
        'with token and ET Id: SUCCESSFUL at 2026-11-07T21:33:26.965+02:00.'
        'Fee:20 RWF. Balance 22262 RWF.',
      )!;
      expect(movement.isOutgoing, isTrue);
      expect(movement.amount, 10000);
      expect(movement.fee, 20);
      expect(movement.counterpartyName, 'TEST PERSON');
    });

    test('money received, worded the other way', () {
      final movement = readMoneyMovement(
        'You have received 100000 RWF from Test Lender (*********009) on your '
        'mobile money account at 2026-11-07 15:04:02. Message from sender: . '
        'Your new balance:778024 RWF. Financial Transaction Id: 31000000005.',
      )!;
      expect(movement.isOutgoing, isFalse);
      expect(movement.amount, 100000);
      expect(movement.reference, '31000000005');
      expect(movement.counterpartyName, 'Test Lender');
    });

    test('a loan repayment, told twice, counts once', () {
      final wallet = addWallet();
      expect(
        payments.receiveMessage(
          '7250 RWF has been used to pay your loan at 2026-11-07 20:50:51. '
          'Your new balance: 32750 RWF. Financial Transaction Id: 31000000006.',
        ),
        MessageResult.recorded,
      );
      expect(
        payments.receiveMessage(
          'Repayment of 7250 RWF initiated by Test Lender for loan id 1 has '
          'been successfully completed 2026-11-07 20:50:51. Loan transaction '
          'id: 1. Financial transaction id: 31000000006. External transaction '
          'id: TEST-1.',
        ),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(wallet), 50000 - 7250);
      expect(ledger.activities().first.description, 'Loan repayment');
    });

    test('cash taken out at an agent goes to the person\'s cash', () {
      final wallet = addWallet();
      final cash = ledger.createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 0,
      );

      payments.receiveMessage(
        'You have via agent: TEST AGENT (*********463), withdrawn 60000 RWF '
        'at 2026-11-07 11:54:10 Balance: 78894 RWF. Fee: 1100 RWF. FT Id: '
        '31000000007.',
      );

      expect(ledger.balanceOf(wallet), 50000 - 60000 - 1100);
      expect(ledger.balanceOf(cash), 60000);
    });

    test('a BK Pay payment to a business, with its date written out', () {
      final movement = readMoneyMovement(
        'BK Pay Beneficiary: TEST SHOP ltd Credited account: 11000001 Debited '
        'account: 100000005678 Amount:RWF 32200 Transaction Charge:RWF 0 Event '
        '#:FTCM00000TEST8 Status: COMPLETED Available Balance: RWF 400,616 '
        'Date: Sat Nov 07 14:00:36 CAT 2026 Channel:MOBILE For enquiry call '
        'BK: 250700000000 / 4455',
      )!;
      expect(movement.amount, 32200);
      expect(movement.counterpartyName, 'TEST SHOP ltd');
      expect(movement.occurredAt.toUtc(), DateTime.utc(2026, 11, 7, 12, 0, 36));
    });

    test('a charge written as null counts as none', () {
      final movement = readMoneyMovement(
        'Bill payment - Credit card payment Credited A/C: 400000xxxxxx1234 '
        'Debited A/C: 100000005678 Amount: RWF 250000.0 Transaction Charge: '
        'RWF null Event #: FTCM00000TEST9 Status: COMPLETED Date: 11/7/26, '
        '1:20 PM Channel:MOBILE Available Balance: RWF null For enquiry call '
        'BK: 250700000000 / 4455',
      )!;
      expect(movement.amount, 250000);
      expect(movement.fee, 0);
    });

    test('dollars, written either way round, in cents', () {
      final toBank = readMoneyMovement(
        'TRANSFER - Test Bank Rwanda Credited account: 3000000001 Debited '
        'account: 100000004321 Amount: USD 432 Transaction Charge: USD 5 '
        'Event #: FTCM00000TESTA Status: COMPLETED Date: 11/7/26, 11:20 AM '
        'Channel:MOBILE Available Balance: USD 611.44 For enquiry call BK: '
        '250700000000 / 4455',
      )!;
      expect(toBank.currency, 'USD');
      expect(toBank.amount, 43200);
      expect(toBank.fee, 500);

      final toCard = readMoneyMovement(
        'TRANSFER Credited account: 400000******4190 Debited account: '
        '100000004321 Amount: 15.0USD Transaction Charge: Event #: '
        'FTCM00000TESTB Status: COMPLETED Date: 11/7/26, 5:44 PM '
        'Channel:MOBILE Available Balance: For enquiry call BK: '
        '250700000000 / 4455',
      )!;
      expect(toCard.currency, 'USD');
      expect(toCard.amount, 1500);
      expect(toCard.fee, 0);
    });

    test('a dollar account\'s alert updates the dollar account only', () {
      addBank();
      final dollars = ledger.createAccount(
        name: 'BK USD',
        type: TrackedAccountType.bank,
        institution: 'Bank of Kigali',
        currency: 'USD',
        maskedIdentifier: '4321',
        openingBalanceMinor: 100000,
      );

      expect(
        payments.receiveMessage(
          'Dear TEST PERSON, your account ********4321 has been debited '
          'USD300.00. Ref: FT00000TESTC on 07-11-2026 18:31:55. Txn '
          'Description: Test transfer . Txn Charge: USD. Notification Charge: '
          'USD0. Available Balance: USD301.34. For inquiries call BK: '
          '250700000000.',
        ),
        MessageResult.recorded,
      );
      expect(ledger.balanceOf(dollars), 100000 - 30000);
    });

    test('a dollar text for a franc account is left alone', () {
      final bank = addBank(digits: '4321');

      payments.receiveMessage(
        'Dear TEST PERSON, your account ********4321 has been credited '
        'USD200.00. Ref: FT00000TESTD on 07-11-2026 18:31:55. Txn '
        'Description: Test . Txn Charge: USD0. Notification Charge: USD0. '
        'Available Balance: USD301.34. For inquiries call BK: 250700000000.',
      );
      expect(ledger.balanceOf(bank), 200000);
    });
  });

  group('the bank\'s mobile banking messages', () {
    // Made up, in the formats of BKeBANK's texts.
    String sent({
      String kind = 'TRANSFER - MTN mobile money',
      String to = '250788123456',
      String amount = '30,000',
      String charge = 'RWF 200',
      String ref = 'FTCM00000TEST1',
      String date = '11/7/26, 4:26 PM',
    }) =>
        '$kind Credited account: $to  Debited account: 100000005678  '
        'Amount: RWF $amount Transaction Charge: $charge Event #: $ref  '
        'Status: COMPLETED Date: $date  Channel:MOBILE Available Balance: '
        'RWF 99,000 For enquiry call BK: 250700000000 / 4455';

    String billPaid() =>
        'Bill payment - Credit card payment Credited A/C: 400000xxxxxx1234 '
        'Debited A/C: 100000005678 Amount: RWF 25000.0 Transaction Charge:  '
        'Event #: FTCM00000TEST2 Status: COMPLETED Date: 11/8/26, 12:43 PM '
        'Channel:MOBILE Available Balance:  For enquiry call BK: '
        '250700000000 / 4455';

    String notification({
      String change = 'Debited',
      String ref = 'FTCM00000TEST3',
      String amount = '20,000.00',
    }) =>
        'Bank of Kigali Alert Notification - Account $change A/c No.: '
        '********5678 Txn Des: Test transfer Txn Amt: RWF${amount}DR Txn '
        'Date: 9 NOV 2026 Tx Ref:$ref A/c Balance: RWF8,038.00 For enquiry '
        'call BK:  250700000000';

    test('reads money sent to a MoMo wallet', () {
      final movement = readMoneyMovement(sent())!;

      expect(movement.isOutgoing, isTrue);
      expect(movement.isFromBank, isTrue);
      expect(movement.amount, 30000);
      expect(movement.fee, 200);
      expect(movement.reference, 'FTCM00000TEST1');
      expect(movement.ownNumber, '100000005678');
      expect(movement.counterpartyNumber, '250788123456');
      expect(movement.occurredAt.toUtc(), DateTime.utc(2026, 11, 7, 14, 26));
    });

    test('reads a transfer to another account, and midnight', () {
      final movement = readMoneyMovement(
        sent(
          kind: 'TRANSFER - Bank of Kigali',
          to: '100000009999',
          charge: 'RWF 0',
          date: '11/7/26, 12:05 AM',
        ),
      )!;

      expect(movement.counterpartyNumber, '100000009999');
      expect(movement.fee, 0);
      expect(movement.occurredAt.toUtc(), DateTime.utc(2026, 11, 6, 22, 5));
    });

    test('reads a bill paid, with what it was for', () {
      final movement = readMoneyMovement(billPaid())!;

      expect(movement.amount, 25000);
      expect(movement.fee, 0);
      expect(movement.description, 'Credit card payment');
      expect(movement.counterpartyNumber, '400000xxxxxx1234');
      expect(movement.occurredAt.toUtc(), DateTime.utc(2026, 11, 8, 10, 43));
    });

    test('reads an alert notification, at noon on its day', () {
      final debited = readMoneyMovement(notification())!;
      expect(debited.isOutgoing, isTrue);
      expect(debited.amount, 20000);
      expect(debited.ownNumber, '5678');
      expect(debited.reference, 'FTCM00000TEST3');
      expect(debited.description, 'Test transfer');
      expect(debited.occurredAt.toUtc(), DateTime.utc(2026, 11, 9, 10));

      final credited = readMoneyMovement(notification(change: 'Credited'))!;
      expect(credited.isOutgoing, isFalse);
    });

    test('money sent to the person\'s own MoMo is a transfer', () {
      final bank = addBank();
      final wallet = addWallet(digits: '3456');

      expect(payments.receiveMessage(sent()), MessageResult.recorded);

      expect(ledger.balanceOf(bank), 200000 - 30000 - 200);
      expect(ledger.balanceOf(wallet), 50000 + 30000);
    });

    test('paying the person\'s own card is a transfer to it', () {
      final bank = addBank();
      final card = ledger.createAccount(
        name: 'Card',
        type: TrackedAccountType.creditCard,
        institution: 'Bank of Kigali',
        maskedIdentifier: '1234',
        // What's owed on the card.
        openingBalanceMinor: 40000,
      );

      expect(payments.receiveMessage(billPaid()), MessageResult.recorded);

      expect(ledger.balanceOf(bank), 200000 - 25000);
      expect(ledger.balanceOf(card), 40000 - 25000);
    });

    test('a transfer and its alert with the same reference count once', () {
      final bank = addBank();
      payments.receiveMessage(
        sent(
          kind: 'TRANSFER - Bank of Kigali',
          to: '100000009999',
          amount: '20,000',
          charge: 'RWF 0',
          ref: 'FTCM00000TEST3',
        ),
      );

      expect(payments.receiveMessage(notification()), MessageResult.duplicate);
      expect(ledger.balanceOf(bank), 200000 - 20000);
    });
  });

  group('the bank\'s account alerts', () {
    // Made up, in the format of BK BANK's alerts.
    String alert({
      String change = 'debited',
      String amount = '12,345',
      String ref = 'FT00000TEST1',
      String account = '********5678',
      String charge = '0',
    }) =>
        'Dear TEST PERSON, your account $account has been $change '
        'RWF$amount. Ref: $ref on 10-11-2026 09:30:00. Txn Description: '
        'Test Payment. Txn Charge: RWF$charge. Notification Charge: RWF0. '
        'Available Balance: RWF6,789. For inquiries call BK: 250700000000.';

    test('reads the amount, account, time, reference and description', () {
      final movement = readMoneyMovement(alert())!;

      expect(movement.isOutgoing, isTrue);
      expect(movement.isFromBank, isTrue);
      expect(movement.amount, 12345);
      expect(movement.fee, 0);
      expect(movement.reference, 'FT00000TEST1');
      expect(movement.ownNumber, '5678');
      expect(movement.description, 'Test Payment');
      expect(movement.occurredAt.toUtc(), DateTime.utc(2026, 11, 10, 7, 30, 0));
    });

    test('money arriving and charges', () {
      final movement = readMoneyMovement(
        alert(change: 'credited', amount: '5,000', charge: '30'),
      )!;
      expect(movement.isOutgoing, isFalse);
      expect(movement.amount, 5000);
      expect(movement.fee, 30);
    });

    test('comes off the bank account, with what it was for', () {
      final bank = addBank();
      now = DateTime.parse('2026-11-11T16:00:00+02:00');

      expect(payments.receiveMessage(alert()), MessageResult.recorded);
      expect(ledger.balanceOf(bank), 200000 - 12345);
      final item = ledger.activities().first;
      expect(item.description, 'Test Payment');
      expect(item.evidence, TransactionEvidence.confirmedByMessage);

      expect(payments.receiveMessage(alert()), MessageResult.duplicate);
      expect(ledger.balanceOf(bank), 200000 - 12345);
    });

    test(
      'an entry from a message waits for the person to say it\'s theirs',
      () {
        addBank();
        now = DateTime.parse('2026-11-11T16:00:00+02:00');
        payments.receiveMessage(alert());
        final id = ledger.activities().first.id;

        expect(ledger.activityItem(id).needsReview, isTrue);

        ledger.confirmFromMessage(id);
        expect(ledger.activityItem(id).needsReview, isFalse);
      },
    );

    test('an entry from a message that isn\'t theirs is reversed', () {
      final bank = addBank();
      now = DateTime.parse('2026-11-11T16:00:00+02:00');
      payments.receiveMessage(alert());
      final id = ledger.activities().first.id;

      ledger.rejectFromMessage(id);

      expect(ledger.activityItem(id).needsReview, isFalse);
      expect(ledger.balanceOf(bank), 200000);
      expect(ledger.correctionsOf(id).single.note, 'Not mine');
      // Saying it twice changes nothing more.
      ledger.rejectFromMessage(id);
      expect(ledger.correctionsOf(id), hasLength(1));
    });

    test('another account at the bank isn\'t touched', () {
      final bank = addBank(digits: '9999');
      expect(payments.receiveMessage(alert()), MessageResult.needsPerson);
      expect(ledger.balanceOf(bank), 200000);
    });

    test('an alert and the eKash message for one movement count once', () {
      final bank = addBank();
      expect(
        payments.receiveMessage(bankToMoMo(event: 'FT00000TEST1')),
        MessageResult.recorded,
      );
      final after = ledger.balanceOf(bank);
      expect(
        payments.receiveMessage(alert(amount: '10,000')),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(bank), after);
    });

    test('is split from other messages in one notification', () {
      final parts = providerMessageParts('${alert()}\n${alert(ref: 'FT2')}');
      expect(parts, hasLength(2));
    });
  });

  group('Airtel Money', () {
    String addAirtel() => ledger.createAccount(
      name: 'Airtel',
      type: TrackedAccountType.mobileWallet,
      // As the account form adds it: tunga can't pay from it yet.
      institution: 'Airtel Money',
      maskedIdentifier: '4058',
      openingBalanceMinor: 20000,
    );

    test('reads money received, with the time from its ID', () {
      final movement = readMoneyMovement(airtelReceived())!;
      expect(movement.source, airtelSource);
      expect(movement.isOutgoing, isFalse);
      expect(movement.amount, 1000);
      expect(movement.fee, 0);
      expect(movement.reference, 'airtel-CI261106.1519.A01380R');
      expect(movement.occurredAt, DateTime.parse('2026-11-06T15:19:00+02:00'));
      expect(movement.counterpartyName, 'TEST PERSON');
      expect(movement.counterpartyNumber, '250788123783');
      expect(movement.counterpartyBank, 'MTN MoMo');
      expect(movement.balanceMinor, 21000);
    });

    test('reads it whatever letters end its ID', () {
      // Made up, in the format of Airtel's real text.
      final movement = readMoneyMovement(
        '151TID CI261210.1043.Q09047R You have received RWF 1000 from TEST '
        'PERSON 250788123783 in MTN Rwanda.Your NEW BALANCE is RWF 1980.',
      )!;
      expect(movement.reference, 'airtel-CI261210.1043.Q09047R');
      expect(movement.amount, 1000);
      expect(movement.occurredAt, DateTime.parse('2026-12-10T10:43:00+02:00'));
      expect(movement.counterpartyNumber, '250788123783');
      expect(movement.balanceMinor, 1980);
    });

    test('reads money sent, with its charge', () {
      final movement = readMoneyMovement(airtelSent())!;
      expect(movement.isOutgoing, isTrue);
      expect(movement.amount, 1000);
      expect(movement.fee, 20);
      expect(movement.counterpartyNumber, '250788123783');
      expect(movement.balanceMinor, 18980);
    });

    test('leaves the first text about money sent, and MTN\'s readers', () {
      expect(
        readMoneyMovement(
          '161TXN (MP261106.1519.E02821) Transaction of RWF 1000 to E Kash '
          'App - 730498 successful.Your NEW BAL is RWF 18980.',
        ),
        isNull,
      );
      expect(readMtnMessage(airtelSent()), isNull);
      expect(readMtnMessage(airtelReceived()), isNull);
    });

    test('an ID with a day that doesn\'t exist isn\'t read', () {
      expect(
        readMoneyMovement(airtelReceived(id: 'CI261131.1519.A01380R')),
        isNull,
      );
    });

    test('reads MoMo\'s text about money from Airtel', () {
      final movement = readMoneyMovement(momoFromAirtel())!;
      expect(movement.source, 'mtn');
      expect(movement.amount, 1000);
      expect(movement.counterpartyName, 'TEST PERSON');
      expect(movement.counterpartyBank, 'Airtel');
    });

    test('money from someone goes to the Airtel wallet only', () {
      final wallet = addWallet();
      final airtel = addAirtel();

      expect(
        payments.receiveMessage(airtelReceived(from: '250788555555')),
        MessageResult.recorded,
      );
      expect(ledger.balanceOf(airtel), 21000);
      expect(ledger.balanceOf(wallet), 50000);
    });

    test('with no Airtel wallet in tunga, nothing happens', () {
      final wallet = addWallet();

      expect(
        payments.receiveMessage(airtelReceived()),
        MessageResult.needsPerson,
      );
      expect(ledger.balanceOf(wallet), 50000);
    });

    test('reading it again doesn\'t count it twice', () {
      final airtel = addAirtel();

      payments.receiveMessage(airtelReceived(from: '250788555555'));
      expect(
        payments.receiveMessage(airtelReceived(from: '250788555555')),
        MessageResult.duplicate,
      );
      expect(ledger.balanceOf(airtel), 21000);
    });

    group('airtime', () {
      // Made up, in the format of Airtel Money's real text.
      String airtime({String to = '735123456'}) =>
          '*149*TID:RC261106.1537.Q05117*S* Airtime of Rwf 1000 succeeded to '
          '$to .Your New Balance Rwf 19000 *EN#';

      test('is read as airtime bought, with the time from its ID', () {
        final movement = readMoneyMovement(airtime())!;
        expect(movement.source, airtelSource);
        expect(movement.isOutgoing, isTrue);
        expect(movement.isAirtime, isTrue);
        expect(movement.amount, 1000);
        expect(movement.fee, 0);
        expect(movement.reference, 'airtel-RC261106.1537.Q05117');
        expect(
          movement.occurredAt,
          DateTime.parse('2026-11-06T15:37:00+02:00'),
        );
        expect(movement.balanceMinor, 19000);
        expect(readMtnMessage(airtime()), isNull);
      });

      test('comes off the Airtel wallet as airtime, once', () {
        final wallet = addWallet();
        final airtel = addAirtel();

        // Even for the wallet's own number, it isn't a transfer.
        expect(
          payments.receiveMessage(airtime(to: '731234058')),
          MessageResult.recorded,
        );
        expect(ledger.balanceOf(airtel), 19000);
        expect(ledger.balanceOf(wallet), 50000);
        final id = ledger.transactionIdForKey(
          'message:airtel-RC261106.1537.Q05117',
        )!;
        expect(ledger.activityItem(id).categoryId, airtimeCategoryId);

        expect(
          payments.receiveMessage(airtime(to: '731234058')),
          MessageResult.duplicate,
        );
        expect(ledger.balanceOf(airtel), 19000);
      });
    });

    group('from MoMo to Airtel', () {
      test('Airtel\'s text, then MTN\'s, make one transfer', () {
        final wallet = addWallet();
        final airtel = addAirtel();

        payments.receiveMessage(airtelReceived());
        final id = ledger.transactionIdForKey(
          'message:airtel-CI261106.1519.A01380R',
        )!;
        expect(ledger.activityItem(id).type, TransactionType.transfer);
        expect(ledger.balanceOf(airtel), 21000);
        expect(ledger.balanceOf(wallet), 49000);

        payments.receiveMessage(mtnToAirtel());
        expect(ledger.balanceOf(airtel), 21000);
        expect(ledger.balanceOf(wallet), 49000 - 20);
      });

      for (final airtelFirst in [true, false]) {
        test('paid from tunga, the payment is confirmed '
            '(${airtelFirst ? 'Airtel' : 'MTN'}\'s text first)', () async {
          final wallet = addWallet();
          final airtel = addAirtel();
          final intent = payments.create(
            PaymentRequest(
              sourceAccountId: wallet,
              destinationKind: DestinationKind.phone,
              destinationIdentifier: '250731234058',
              amountMinor: 1000,
              recipientName: 'Test Person',
            ),
            clientKey: 'own-airtel',
          );
          await payments.send(intent.id);

          if (airtelFirst) payments.receiveMessage(airtelReceived());
          payments.receiveMessage(mtnToAirtel());
          if (!airtelFirst) payments.receiveMessage(airtelReceived());

          expect(
            payments.get(intent.id).status,
            PaymentStatus.confirmedByMessage,
          );
          expect(ledger.balanceOf(wallet), 50000 - 1020);
          expect(ledger.balanceOf(airtel), 21000);
        });
      }

      test(
        'an earlier payment that day, already answered, isn\'t it',
        () async {
          final wallet = addWallet();
          addAirtel();
          Future<String> pay(String key) async {
            final intent = payments.create(
              PaymentRequest(
                sourceAccountId: wallet,
                destinationKind: DestinationKind.phone,
                destinationIdentifier: '250731234058',
                amountMinor: 1000,
                recipientName: 'Test Person',
              ),
              clientKey: key,
            );
            await payments.send(intent.id);
            return intent.id;
          }

          final earlier = await pay('morning');
          payments.reportCompleted(earlier);
          now = now.add(const Duration(minutes: 10));
          final later = await pay('later');

          expect(payments.receiveMessage(mtnToAirtel()), MessageResult.applied);
          expect(payments.get(later).status, PaymentStatus.confirmedByMessage);
          expect(
            payments.get(earlier).status,
            PaymentStatus.userReportedCompleted,
          );
        },
      );

      test('MTN\'s, then Airtel\'s, end up the same', () {
        final wallet = addWallet();
        final airtel = addAirtel();

        payments.receiveMessage(mtnToAirtel());
        payments.receiveMessage(airtelReceived());

        expect(ledger.balanceOf(wallet), 49000 - 20);
        expect(ledger.balanceOf(airtel), 21000);
      });
    });

    group('from Airtel to MoMo', () {
      test('Airtel\'s text, then MTN\'s, make one transfer', () {
        final wallet = addWallet();
        final airtel = addAirtel();

        payments.receiveMessage(airtelSent());
        final id = ledger.transactionIdForKey(
          'message:airtel-MP261106.1519.E02821',
        )!;
        expect(ledger.activityItem(id).type, TransactionType.transfer);
        expect(ledger.balanceOf(airtel), 20000 - 1020);
        expect(ledger.balanceOf(wallet), 51000);

        payments.receiveMessage(momoFromAirtel());
        expect(ledger.balanceOf(airtel), 20000 - 1020);
        expect(ledger.balanceOf(wallet), 51000);
      });

      test('MTN\'s, then Airtel\'s, end up the same', () {
        final wallet = addWallet();
        final airtel = addAirtel();

        payments.receiveMessage(momoFromAirtel());
        payments.receiveMessage(airtelSent());

        expect(ledger.balanceOf(wallet), 51000);
        expect(ledger.balanceOf(airtel), 20000 - 1020);
      });
    });
  });
}
