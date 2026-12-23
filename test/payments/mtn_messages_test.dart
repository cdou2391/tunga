import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/widgets/haptics.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/payment_status_screen.dart';
import 'package:tunga/payments/provider_messages.dart';
import 'package:tunga/payments/rails/mtn_messages.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

// Made up, in the format of MTN's real message.
String sentMessage({
  String amount = '500',
  String number = '250788123456',
  String at = '2026-11-05 18:47:49',
  String fee = '20',
}) =>
    '*165*S*$amount RWF transferred to Test PERSON ($number) at $at .'
    'Fee: ${fee}RWF.Balance: 42230RWF.Dial *182*1*3# and send money abroad *EN#';

// Made up, in the format of MTN's real message about money sent through eKash
// to an Airtel number: a bank payment's, with Airtel for the bank.
String airtelMessage({
  String amount = '2000',
  String name = 'TEST PERSON',
  String id = '10000000005',
  String at = '2026-11-05T18:52:31.066+02:00',
}) =>
    'TransactionId: $id Your payment of $amount RWF to $name at Airtel with '
    'token and ET Id:  SUCCESSFUL at $at.Fee: 20 RWF. Balance 32210 RWF.';

// Made up, in the format of MTN's real message about a bank payment.
String bankMessage({
  String amount = '10000',
  String name = 'TEST PERSON',
  String bank = 'BANK OF KIGALI',
  String id = '10000000001',
  String at = '2026-11-05T18:52:31.066+02:00',
  String fee = '20',
}) =>
    'TransactionId: $id Your payment of $amount RWF to $name at $bank with '
    'token and ET Id:  SUCCESSFUL at $at.Fee:$fee RWF. Balance 32210 RWF.';

// Made up, in the format of the bank's real message.
String reachedBankMessage({
  String account = '00012345678',
  String amount = '10000.00',
  String event = 'FT000000000',
  String status = 'COMPLETED',
  String at = '2026-11-05T18:52:31+02:00',
}) =>
    'TRANSFER - EKASH Sender Test PERSON Beneficiary: TEST PERSON '
    'Credited account: $account Debited account: 250788123456 '
    'Amount: $amount Event #: ${event}Status: $status Date: $at';

// Made up, in the format of MTN's real message about paying a merchant.
String merchantMessage({
  String amount = '4,800',
  String code = '1234567',
  String id = '50000000001',
  String fee = '0',
  String name = 'TEST SHOP Limited',
}) =>
    'TxId:$id*S*Your payment of $amount RWF to $name $code was '
    'completed at 2026-11-05 18:52:47.  Balance: 27,390 RWF. Fee $fee RWF.*EN#.';

// Made up, in the format of MTN's real message about buying airtime.
String airtimeMessage({
  String amount = '1000',
  String id = '70000000001',
  String fee = '0',
}) =>
    '*162*TxId:$id*S*Your payment of $amount RWF to Airtime with token  and '
    'ET Id: $id was completed at 2026-11-05 18:52:52. Fee $fee RWF. '
    'Balance: 550 RWF . Message: - -. *EN#';

class _Dialer implements UssdDialer {
  final List<String> opened = [];

  @override
  Future<bool> open(String code) async {
    opened.add(code);
    return true;
  }
}

class _FakeMessages implements ProviderMessages {
  List<String> showing = const [];
  bool failsToRead = false;
  bool enabled = true;
  final controller = StreamController<String>.broadcast();

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> openSettings() async {}

  @override
  Future<List<String>> active() async {
    if (failsToRead) throw Exception('no access');
    return showing;
  }

  @override
  Stream<String> get incoming => controller.stream;
}

/// Reads the inbox as well as notifications.
class _FakeInbox extends _FakeMessages implements SmsInbox {
  List<SmsText> unread = const [];
  bool failsToReadInbox = false;
  int acknowledged = 0;

  @override
  Future<bool> hasSmsAccess() async => true;

  @override
  Future<SmsAccess> requestSmsAccess() async => SmsAccess.granted;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<List<SmsText>> unreadSms() async {
    if (failsToReadInbox) throw Exception('no access');
    return unread;
  }

  @override
  Future<void> acknowledgeSms() async => acknowledged++;

  List<SmsText> history = const [];

  @override
  Future<List<SmsText>> smsSince(DateTime since) async => history;
}

SmsText _text(String body) => SmsText(
  sender: 'M-Money',
  body: body,
  receivedAt: DateTime.utc(2026, 11, 12),
);

void main() {
  group('reading the message', () {
    test('reads the amount, number, time and fee', () {
      final facts = readMtnMessage(sentMessage())!;

      expect(facts.state, ProviderState.completed);
      expect(facts.amountMinor, 500);
      expect(facts.destinationIdentifier, '250788123456');
      expect(facts.feeMinor, 20);
      expect(facts.occurredAt.toUtc(), DateTime.utc(2026, 11, 5, 16, 47, 49));
    });

    test('reads a bank payment\'s amount, bank, name, time and fee', () {
      final facts = readMtnMessage(bankMessage())!;

      expect(facts.state, ProviderState.completed);
      expect(facts.amountMinor, 10000);
      expect(facts.destinationIdentifier, isNull);
      expect(facts.destinationBank, 'BANK OF KIGALI');
      expect(facts.recipientName, 'TEST PERSON');
      expect(facts.feeMinor, 20);
      expect(facts.providerReference, 'mtn-10000000001');
      expect(
        facts.occurredAt.toUtc(),
        DateTime.utc(2026, 11, 5, 16, 52, 31, 66),
      );
    });

    test('eKash\'s SMS and USSD fee counts in the fee', () {
      // Made up, in the format of MTN's message since December 2026.
      const message =
          'TransactionId: 30000000001 Your payment of 1000 RWF to TEST PERSON '
          'at BANK OF KIGALI with token and ET Id:  SUCCESSFUL at '
          '2026-12-06T17:47:32.674+02:00.Fee: 20 RWF, Additional Fee: 20 RWF '
          'for SMS and USSD. Balance 39014 RWF.';
      final facts = readMtnMessage(message)!;
      expect(facts.amountMinor, 1000);
      expect(facts.feeMinor, 40);
      expect(facts.destinationBank, 'BANK OF KIGALI');
      final movement = readMoneyMovement(message)!;
      expect(movement.fee, 40);
      expect(movement.balanceMinor, 39014);
    });

    test('reads eKash to Airtel, with Airtel for the bank', () {
      // Made up, in the format of MTN's real message.
      final facts = readMtnMessage(airtelMessage(amount: '1000'))!;
      expect(facts.amountMinor, 1000);
      expect(facts.feeMinor, 20);
      expect(facts.destinationBank, 'Airtel');
      expect(facts.recipientName, 'TEST PERSON');
      expect(facts.state, ProviderState.completed);
    });

    test('a bank payment that failed is read as failed, with no fee', () {
      // Made up, in the format of MTN's message.
      const message =
          'TransactionId: 30000000002 Your payment of 1000 RWF to TEST PERSON '
          'at IMBANK with token and ET Id:  FAILED at '
          '2026-12-06T19:49:20.743+02:00.Fee: 20 RWF, Additional Fee: 20 RWF '
          'for SMS and USSD. Balance 39014 RWF.';
      final facts = readMtnMessage(message)!;
      expect(facts.state, ProviderState.failed);
      expect(facts.amountMinor, 1000);
      expect(facts.destinationBank, 'IMBANK');
      expect(facts.feeMinor, isNull);
      // No money moved, so it's no transaction.
      expect(readMoneyMovement(message), isNull);
    });

    test('reads the bank\'s message about money arriving', () {
      final facts = readMtnMessage(reachedBankMessage())!;

      expect(facts.state, ProviderState.completed);
      expect(facts.amountMinor, 10000);
      expect(facts.destinationIdentifier, '00012345678');
      expect(facts.providerReference, 'bank-FT000000000');
      expect(facts.occurredAt.toUtc(), DateTime.utc(2026, 11, 5, 16, 52, 31));
    });

    test('the bank\'s message must say it completed', () {
      expect(readMtnMessage(reachedBankMessage(status: 'PENDING')), isNull);
    });

    test('reads a merchant payment\'s amount, code, name, time and fee', () {
      final facts = readMtnMessage(merchantMessage())!;

      expect(facts.state, ProviderState.completed);
      expect(facts.amountMinor, 4800);
      expect(facts.destinationIdentifier, '1234567');
      expect(facts.recipientName, 'TEST SHOP Limited');
      expect(facts.feeMinor, 0);
      expect(facts.providerReference, 'mtn-50000000001');
      expect(facts.occurredAt.toUtc(), DateTime.utc(2026, 11, 5, 16, 52, 47));
    });

    test('a merchant name with numbers keeps them in the name', () {
      final facts = readMtnMessage(
        merchantMessage().replaceFirst('TEST SHOP', 'SHOP 24'),
      )!;

      expect(facts.recipientName, 'SHOP 24 Limited');
      expect(facts.destinationIdentifier, '1234567');
    });

    test('reads an airtime purchase\'s amount, time and fee', () {
      final facts = readMtnMessage(airtimeMessage(fee: '5'))!;

      expect(facts.state, ProviderState.completed);
      expect(facts.isAirtime, isTrue);
      expect(facts.amountMinor, 1000);
      expect(facts.destinationIdentifier, isNull);
      expect(facts.feeMinor, 5);
      expect(facts.providerReference, 'mtn-70000000001');
      expect(facts.occurredAt.toUtc(), DateTime.utc(2026, 11, 5, 16, 52, 52));
    });

    test('reads amounts with commas', () {
      final facts = readMtnMessage(sentMessage(amount: '1,500,000'))!;

      expect(facts.amountMinor, 1500000);
    });

    test('the same message always gets the same reference', () {
      expect(
        readMtnMessage(sentMessage())!.providerReference,
        readMtnMessage(sentMessage())!.providerReference,
      );
      expect(
        readMtnMessage(sentMessage())!.providerReference,
        isNot(readMtnMessage(sentMessage(amount: '600'))!.providerReference),
      );
    });

    for (final (label, message) in [
      ('an unrelated message', 'Your bundle expires tomorrow'),
      ('a different MTN message', '*165*R*You received 500 RWF from someone'),
      ('text that only mentions the format', 'Hi ${sentMessage()}'),
      ('a number that is not Rwandan', sentMessage(number: '254712345678')),
    ]) {
      test('ignores $label', () {
        expect(readMtnMessage(message), isNull);
      });
    }
  });

  group('confirming a payment', () {
    late TestDatabase database;
    late Ledger ledger;
    late String wallet;
    late PaymentOrchestrator payments;
    late _Dialer dialer;
    late DateTime now;

    setUp(() {
      now = DateTime.parse('2026-11-05T18:47:00+02:00');
      database = TestDatabase();
      // Opened after every message here, so only a waiting payment can use one.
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
        now: () => now,
      );
    });

    tearDown(() => database.dispose());

    var payCount = 0;

    Future<PaymentIntent> pay({int amount = 500}) async {
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: '250788123456',
          amountMinor: amount,
        ),
        clientKey: 'test-${payCount++}',
      );
      return payments.send(intent.id);
    }

    test('a matching message confirms and records it once', () async {
      final intent = await pay();
      final before = ledger.balanceOf(wallet);

      expect(payments.receiveMessage(sentMessage()), MessageResult.applied);
      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(ledger.balanceOf(wallet), before - 520);

      expect(payments.receiveMessage(sentMessage()), MessageResult.duplicate);
      expect(ledger.balanceOf(wallet), before - 520);
    });

    test('the fee recorded is the one MTN charged', () async {
      final intent = await pay();
      final before = ledger.balanceOf(wallet);

      payments.receiveMessage(sentMessage(fee: '35'));

      expect(ledger.balanceOf(wallet), before - 535);
      expect(payments.get(intent.id).knownFeeMinor, 35);
    });

    test('a small difference in clocks still matches', () async {
      now = DateTime.parse('2026-11-05T18:48:30+02:00');
      await pay();

      expect(payments.receiveMessage(sentMessage()), MessageResult.applied);
    });

    test('a message from well before the payment doesn\'t match', () async {
      now = DateTime.parse('2026-11-05T19:30:00+02:00');
      final intent = await pay();

      expect(payments.receiveMessage(sentMessage()), MessageResult.needsPerson);
      expect(payments.get(intent.id).status.isPosted, isFalse);
    });

    test('a different amount doesn\'t match', () async {
      final intent = await pay(amount: 600);

      expect(payments.receiveMessage(sentMessage()), MessageResult.needsPerson);
      expect(payments.get(intent.id).status.isPosted, isFalse);
    });

    test('the same payment started again confirms the latest', () async {
      final first = await pay();
      now = now.add(const Duration(seconds: 5));
      final second = await pay();

      expect(payments.receiveMessage(sentMessage()), MessageResult.applied);
      expect(payments.get(first.id).status.isPosted, isFalse);
      expect(payments.get(second.id).status, PaymentStatus.confirmedByMessage);

      // Read again, the same text changes nothing.
      expect(payments.receiveMessage(sentMessage()), MessageResult.duplicate);
      expect(payments.get(first.id).status.isPosted, isFalse);

      // Both went through: the next text is the earlier one's.
      expect(
        payments.receiveMessage(sentMessage(at: '2026-11-05 18:47:58')),
        MessageResult.applied,
      );
      expect(payments.get(first.id).status, PaymentStatus.confirmedByMessage);
    });

    test('it stays correct after the person already said yes', () async {
      final intent = await pay();
      payments.reportCompleted(intent.id);
      final before = ledger.balanceOf(wallet);

      expect(payments.receiveMessage(sentMessage()), MessageResult.applied);

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(ledger.balanceOf(wallet), before);
    });

    group('a payment to your own bank account', () {
      late String bk;

      Future<PaymentIntent> payOwn({
        String account = '00012345678',
        String bank = 'Bank of Kigali',
      }) async {
        final beneficiary = ledger.beneficiaries.add(
          name: 'Test Person',
          partyType: PartyType.person,
          kind: DestinationKind.bankAccount,
          provider: bank,
          identifier: account,
        );
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.bankAccount,
            destinationIdentifier: account,
            amountMinor: 10000,
            beneficiaryId: beneficiary,
            recipientName: 'Test Person',
            destinationProvider: bank,
            knownFeeMinor: 20,
          ),
          clientKey: 'own-$account',
        );
        return payments.send(intent.id);
      }

      String addBank({String? digits = '5678', String name = 'BK'}) =>
          bk = ledger.createAccount(
            name: name,
            type: TrackedAccountType.bank,
            institution: 'Bank of Kigali',
            maskedIdentifier: digits,
            openingBalanceMinor: 1000,
          );

      test(
        'MTN\'s message moves the money across, without counting it twice',
        () async {
          addBank();
          final intent = await payOwn();
          final walletBefore = ledger.balanceOf(wallet);

          expect(payments.receiveMessage(bankMessage()), MessageResult.applied);

          expect(payments.get(intent.id).destinationAccountId, bk);
          expect(ledger.balanceOf(bk), 11000);
          expect(ledger.balanceOf(wallet), walletBefore - 10020);

          // The bank's message then arrives. It changes nothing more.
          payments.receiveMessage(reachedBankMessage());

          expect(ledger.balanceOf(bk), 11000);
          expect(ledger.balanceOf(wallet), walletBefore - 10020);
        },
      );

      test(
        'the bank\'s message alone confirms it and updates the balance',
        () async {
          addBank();
          final intent = await payOwn();

          expect(
            payments.receiveMessage(reachedBankMessage()),
            MessageResult.applied,
          );

          expect(
            payments.get(intent.id).status,
            PaymentStatus.confirmedByMessage,
          );
          expect(ledger.balanceOf(bk), 11000);

          // MTN's message then arrives, and changes nothing more.
          payments.receiveMessage(bankMessage());
          expect(ledger.balanceOf(bk), 11000);
        },
      );

      test('answering yourself updates the balance too', () async {
        addBank();
        final intent = await payOwn();

        payments.reportCompleted(intent.id);

        expect(ledger.balanceOf(bk), 11000);
      });

      test('the balance doesn\'t move until there\'s evidence', () async {
        addBank();
        final intent = await payOwn();

        expect(ledger.balanceOf(bk), 1000);

        payments.reportFailed(intent.id);
        expect(ledger.balanceOf(bk), 1000);
      });

      test('net worth only drops by the fee', () async {
        addBank();
        final before = ledger.netWorth()['RWF']!;
        await payOwn();

        payments.receiveMessage(bankMessage());

        expect(ledger.netWorth()['RWF'], before - 20);
      });

      test(
        'the whole account number works as well as its last digits',
        () async {
          addBank(digits: '00012345678');
          final intent = await payOwn();

          expect(payments.get(intent.id).destinationAccountId, bk);
        },
      );

      for (final (label, digits) in [
        ('no number saved', null),
        ('another number', '9999'),
        ('too few digits to be sure', '78'),
      ]) {
        test('an account with $label isn\'t assumed to be yours', () async {
          addBank(digits: digits);
          final intent = await payOwn();

          expect(payments.get(intent.id).destinationAccountId, isNull);
        });
      }

      test('the same digits at another bank aren\'t yours', () async {
        addBank();
        final intent = await payOwn(bank: 'BPR Bank');

        expect(payments.get(intent.id).destinationAccountId, isNull);
      });

      test('two accounts it could be aren\'t assumed', () async {
        addBank();
        addBank(name: 'BK 2');
        final intent = await payOwn();

        expect(payments.get(intent.id).destinationAccountId, isNull);
      });

      test('the bank\'s message for another account changes nothing', () async {
        addBank();
        final intent = await payOwn();

        expect(
          payments.receiveMessage(reachedBankMessage(account: '00099999999')),
          MessageResult.needsPerson,
        );
        expect(payments.get(intent.id).status.isPosted, isFalse);
      });
    });

    group('a merchant payment', () {
      Future<PaymentIntent> payMerchant({
        String code = '1234567',
        int amount = 4800,
      }) async {
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.merchantCode,
            destinationIdentifier: code,
            amountMinor: amount,
          ),
          clientKey: 'merchant-$code-$amount',
        );
        return payments.send(intent.id);
      }

      test('a matching message confirms it, with MTN\'s fee', () async {
        final intent = await payMerchant();
        final before = ledger.balanceOf(wallet);

        expect(
          payments.receiveMessage(merchantMessage(fee: '10')),
          MessageResult.applied,
        );

        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(payments.get(intent.id).knownFeeMinor, 10);
        expect(ledger.balanceOf(wallet), before - 4810);
      });

      test('a code typed with leading zeros still matches', () async {
        final intent = await payMerchant(code: '001234567');

        expect(
          payments.receiveMessage(merchantMessage()),
          MessageResult.applied,
        );
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
      });

      // Paid by typing or scanning the code, not by choosing the beneficiary.
      String saveShop(String name, {String code = '1234567'}) =>
          ledger.beneficiaries.add(
            name: name,
            partyType: PartyType.business,
            kind: DestinationKind.merchantCode,
            provider: 'MTN MoMo',
            identifier: code,
          );

      test('a code saved on a beneficiary links it to them, whatever name '
          'MTN gives', () async {
        final shop = saveShop('Corner shop');
        final intent = await payMerchant(code: '01234567');

        payments.receiveMessage(merchantMessage());

        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.activities(beneficiaryId: shop), hasLength(1));
      });

      /// Who the payment's transaction was with, and its category.
      ({String? name, String category}) posted(String intentId) {
        final row = database.db
            .select(
              '''
          SELECT t.counterparty_name, la.name AS category
          FROM transactions t
          JOIN ledger_entries e
            ON e.transaction_id = t.id AND e.line = 'PRINCIPAL'
          JOIN ledger_accounts la
            ON la.id = e.ledger_account_id AND la.kind = 'EXPENSE'
          WHERE t.payment_intent_id = ?
          ''',
              [intentId],
            )
            .single;
        return (
          name: row['counterparty_name'] as String?,
          category: row['category'] as String,
        );
      }

      group('a code typed, with no name', () {
        final supermarket = merchantMessage(name: 'TEST SUPERMARKET');

        test('takes the text\'s name, and a category from it', () async {
          final intent = await payMerchant();

          payments.receiveMessage(supermarket);

          expect(posted(intent.id), (
            name: 'TEST SUPERMARKET',
            category: 'Groceries',
          ));
          expect(payments.get(intent.id).recipientName, 'TEST SUPERMARKET');
        });

        test(
          'already reported as gone, it\'s named when the text comes',
          () async {
            final intent = await payMerchant();
            payments.reportCompleted(intent.id);
            expect(posted(intent.id).name, isNull);

            payments.receiveMessage(supermarket);

            expect(posted(intent.id), (
              name: 'TEST SUPERMARKET',
              category: 'Groceries',
            ));
          },
        );

        test('a name it was paid under stays', () async {
          final intent = payments.create(
            PaymentRequest(
              sourceAccountId: wallet,
              destinationKind: DestinationKind.merchantCode,
              destinationIdentifier: '1234567',
              amountMinor: 4800,
              recipientName: 'Corner shop',
            ),
            clientKey: 'named',
          );
          await payments.send(intent.id);

          payments.receiveMessage(supermarket);

          expect(posted(intent.id).name, 'Corner shop');
        });

        test('a category chosen to pay stays', () async {
          final intent = payments.create(
            PaymentRequest(
              sourceAccountId: wallet,
              destinationKind: DestinationKind.merchantCode,
              destinationIdentifier: '1234567',
              amountMinor: 4800,
              categoryId: 'category:restaurants',
            ),
            clientKey: 'chosen',
          );
          await payments.send(intent.id);

          payments.receiveMessage(supermarket);

          expect(posted(intent.id), (
            name: 'TEST SUPERMARKET',
            category: 'Fast food and restaurants',
          ));
        });

        test('a name that says nothing leaves it Uncategorized', () async {
          final intent = await payMerchant();

          payments.receiveMessage(merchantMessage(name: 'TEST TRADING Ltd'));

          expect(posted(intent.id), (
            name: 'TEST TRADING Ltd',
            category: 'Uncategorized',
          ));
        });
      });

      test('another code doesn\'t match', () async {
        final intent = await payMerchant(code: '7654321');

        payments.receiveMessage(merchantMessage());

        expect(payments.get(intent.id).status.isPosted, isFalse);
      });

      test('the payment screen knows to wait for it', () async {
        final intent = await payMerchant();

        expect(payments.canSettleByMessage(intent.id), isTrue);
      });

      // A merchant paid into a bank: MTN names the business and the bank, with
      // no code.
      test('a message worded as paid into a bank confirms it', () async {
        final intent = await payMerchant(amount: 12345);
        final before = ledger.balanceOf(wallet);

        expect(
          payments.receiveMessage(
            bankMessage(
              amount: '12345',
              name: 'TEST FUEL/TEST STATION 1',
              fee: '0',
            ),
          ),
          MessageResult.applied,
        );
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.balanceOf(wallet), before - 12345);
      });

      test('worded as paid into a bank, the same payment started again '
          'confirms the latest', () async {
        final first = await payMerchant(code: '11000003', amount: 12345);
        now = now.add(const Duration(minutes: 3));
        final second = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.merchantCode,
            destinationIdentifier: '11000003',
            amountMinor: 12345,
          ),
          clientKey: 'merchant-again',
        );
        await payments.send(second.id);

        expect(
          payments.receiveMessage(
            bankMessage(amount: '12345', name: 'TEST FUEL/TEST STATION 1'),
          ),
          MessageResult.applied,
        );
        expect(
          payments.get(second.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(payments.get(first.id).status.isPosted, isFalse);
      });

      test('worded as paid into a bank, two different codes are left to the '
          'person', () async {
        final first = await payMerchant(code: '11000003', amount: 12345);
        final second = await payMerchant(code: '11000004', amount: 12345);

        expect(
          payments.receiveMessage(
            bankMessage(amount: '12345', name: 'TEST FUEL/TEST STATION 1'),
          ),
          MessageResult.needsPerson,
        );
        expect(payments.get(first.id).status.isPosted, isFalse);
        expect(payments.get(second.id).status.isPosted, isFalse);
      });

      test('worded as paid into a bank, another amount doesn\'t', () async {
        final intent = await payMerchant(amount: 12345);

        payments.receiveMessage(bankMessage(amount: '12000', fee: '0'));

        expect(payments.get(intent.id).status.isPosted, isFalse);
      });
    });

    test('a number saved on two beneficiaries links to neither', () async {
      // The same account number may be saved at two banks.
      String save(String name, String bank) => ledger.beneficiaries.add(
        name: name,
        partyType: PartyType.person,
        kind: DestinationKind.bankAccount,
        provider: bank,
        identifier: '00012345678',
      );
      final first = save('First Person', 'Bank of Kigali');
      final second = save('Second Person', 'I&M Bank');
      final created = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.bankAccount,
          destinationIdentifier: '00012345678',
          amountMinor: 1000,
          destinationProvider: 'I&M Bank',
        ),
        clientKey: 'typed-account',
      );
      final intent = await payments.send(created.id);

      payments.reportCompleted(intent.id);

      expect(
        payments.get(intent.id).status,
        PaymentStatus.userReportedCompleted,
      );
      expect(ledger.activities(beneficiaryId: first), isEmpty);
      expect(ledger.activities(beneficiaryId: second), isEmpty);
    });

    test('a number typed and reported paid links to its beneficiary', () async {
      final annette = ledger.beneficiaries.add(
        name: 'Annette',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
      final intent = await pay();

      payments.reportCompleted(intent.id);

      expect(
        payments.get(intent.id).status,
        PaymentStatus.userReportedCompleted,
      );
      expect(ledger.activities(beneficiaryId: annette), hasLength(1));
    });

    group('buying airtime', () {
      Future<PaymentIntent> buy({
        String destination = airtimeForSelf,
        int amount = 1000,
        String key = 'airtime',
      }) async {
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.airtime,
            destinationIdentifier: destination,
            amountMinor: amount,
            recipientName: 'Airtime',
          ),
          clientKey: key,
        );
        return payments.send(intent.id);
      }

      test('its message confirms it, with MTN\'s fee', () async {
        final intent = await buy();
        final before = ledger.balanceOf(wallet);

        expect(
          payments.receiveMessage(airtimeMessage(fee: '5')),
          MessageResult.applied,
        );

        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(payments.get(intent.id).knownFeeMinor, 5);
        expect(ledger.balanceOf(wallet), before - 1005);
        expect(
          payments.receiveMessage(airtimeMessage(fee: '5')),
          MessageResult.duplicate,
        );
      });

      test('it works for airtime for someone else too', () async {
        final intent = await buy(destination: '250788123456');

        expect(
          payments.receiveMessage(airtimeMessage()),
          MessageResult.applied,
        );
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
      });

      test('airtime for a saved number shows under them', () async {
        final annette = ledger.beneficiaries.add(
          name: 'Annette',
          partyType: PartyType.person,
          kind: DestinationKind.phone,
          provider: 'MTN MoMo',
          identifier: '0788123456',
        );
        final intent = await buy(destination: '250788123456');

        payments.receiveMessage(airtimeMessage());

        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.activities(beneficiaryId: annette), hasLength(1));
      });

      test('airtime for the person themselves isn\'t anyone\'s', () async {
        final annette = ledger.beneficiaries.add(
          name: 'Annette',
          partyType: PartyType.person,
          kind: DestinationKind.phone,
          provider: 'MTN MoMo',
          identifier: '0788123456',
        );
        final intent = await buy();

        payments.receiveMessage(airtimeMessage());

        expect(payments.get(intent.id).status.isPosted, isTrue);
        expect(ledger.activities(beneficiaryId: annette), isEmpty);
      });

      test('two purchases it could be leave it to the person', () async {
        final first = await buy();
        final second = await buy(destination: '250788123456', key: 'other');

        expect(
          payments.receiveMessage(airtimeMessage()),
          MessageResult.needsPerson,
        );
        expect(payments.get(first.id).status.isPosted, isFalse);
        expect(payments.get(second.id).status.isPosted, isFalse);
      });

      test('another amount doesn\'t match', () async {
        final intent = await buy(amount: 2000);

        payments.receiveMessage(airtimeMessage());

        expect(payments.get(intent.id).status.isPosted, isFalse);
      });

      test('a message about money sent can\'t settle airtime', () async {
        final intent = await buy(destination: '250788123456', amount: 500);

        payments.receiveMessage(sentMessage());

        expect(payments.get(intent.id).status.isPosted, isFalse);
      });

      test('an airtime message can\'t settle money sent', () async {
        final intent = await pay(amount: 1000);

        payments.receiveMessage(airtimeMessage());

        expect(payments.get(intent.id).status.isPosted, isFalse);
      });

      test('the payment screen knows to wait for it', () async {
        final intent = await buy();

        expect(payments.canSettleByMessage(intent.id), isTrue);
      });
    });

    group('eKash to an Airtel number', () {
      Future<PaymentIntent> send({
        String number = '250728123456',
        String? name = 'Test Person',
        int amount = 2000,
      }) async {
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.phone,
            destinationIdentifier: number,
            amountMinor: amount,
            recipientName: name,
          ),
          clientKey: 'person-$number-$amount',
        );
        return payments.send(intent.id);
      }

      test('its text confirms it, with the fee', () async {
        final intent = await send();
        final before = ledger.balanceOf(wallet);

        expect(payments.receiveMessage(airtelMessage()), MessageResult.applied);
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.balanceOf(wallet), before - 2020);
      });

      test('it can\'t settle money sent to an MTN number', () async {
        final momo = await send(number: '250788123456');

        payments.receiveMessage(airtelMessage());

        expect(payments.get(momo.id).status.isPosted, isFalse);
      });

      test('a bank\'s text can\'t settle it', () async {
        final intent = await send();

        payments.receiveMessage(
          bankMessage(amount: '2000', bank: 'BANK OF KIGALI'),
        );

        expect(payments.get(intent.id).status.isPosted, isFalse);
      });

      test('it can\'t settle a bank payment', () async {
        final beneficiary = ledger.beneficiaries.add(
          name: 'Test Person',
          partyType: PartyType.person,
          kind: DestinationKind.bankAccount,
          provider: 'Bank of Kigali',
          identifier: '00012345678',
        );
        final created = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.bankAccount,
            destinationIdentifier: '00012345678',
            amountMinor: 2000,
            beneficiaryId: beneficiary,
            recipientName: 'Test Person',
            destinationProvider: 'Bank of Kigali',
          ),
          clientKey: 'bank-for-airtel',
        );
        final bank = await payments.send(created.id);

        payments.receiveMessage(airtelMessage());

        expect(payments.get(bank.id).status.isPosted, isFalse);
      });

      test('the name chooses between two that fit', () async {
        await send(name: 'Someone Else');
        final named = await send(number: '250738123456');

        expect(payments.receiveMessage(airtelMessage()), MessageResult.applied);
        expect(payments.get(named.id).status, PaymentStatus.confirmedByMessage);
      });

      test('a failed one marks it failed', () async {
        final intent = await send();

        payments.receiveMessage(
          airtelMessage().replaceFirst('SUCCESSFUL', 'FAILED'),
        );

        expect(payments.get(intent.id).status, PaymentStatus.failed);
      });
    });

    group('a bank payment', () {
      Future<PaymentIntent> payBank({
        int amount = 10000,
        String name = 'Test Person',
        String bank = 'Bank of Kigali',
        String account = '00012345678',
      }) async {
        final beneficiary = ledger.beneficiaries.add(
          name: name,
          partyType: PartyType.person,
          kind: DestinationKind.bankAccount,
          provider: bank,
          identifier: account,
        );
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.bankAccount,
            destinationIdentifier: account,
            amountMinor: amount,
            beneficiaryId: beneficiary,
            recipientName: name,
            destinationProvider: bank,
          ),
          clientKey: 'bank-$account',
        );
        return payments.send(intent.id);
      }

      test('a matching message confirms it, with MTN\'s fee', () async {
        final intent = await payBank();
        final before = ledger.balanceOf(wallet);

        expect(payments.receiveMessage(bankMessage()), MessageResult.applied);

        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.balanceOf(wallet), before - 10020);
        expect(payments.get(intent.id).knownFeeMinor, 20);
        expect(payments.receiveMessage(bankMessage()), MessageResult.duplicate);
      });

      test('a failed message marks it failed and records nothing', () async {
        final intent = await payBank();
        final before = ledger.balanceOf(wallet);
        final failed = bankMessage().replaceFirst('SUCCESSFUL', 'FAILED');

        expect(payments.receiveMessage(failed), MessageResult.applied);
        expect(payments.get(intent.id).status, PaymentStatus.failed);
        expect(ledger.balanceOf(wallet), before);
        expect(payments.receiveMessage(failed), MessageResult.duplicate);
      });

      test('a failed message undoes a payment reported done', () async {
        final intent = await payBank();
        final before = ledger.balanceOf(wallet);
        payments.reportCompleted(intent.id);
        expect(ledger.balanceOf(wallet), lessThan(before));

        payments.receiveMessage(
          bankMessage().replaceFirst('SUCCESSFUL', 'FAILED'),
        );
        expect(payments.get(intent.id).status, PaymentStatus.reversed);
        expect(ledger.balanceOf(wallet), before);
      });

      test('part of the name is enough, whatever the capitals', () async {
        await payBank(name: 'test');

        expect(payments.receiveMessage(bankMessage()), MessageResult.applied);
      });

      test('the only one that fits matches, whatever the name', () async {
        // MTN gives the account holder's name, not what the person saved.
        final intent = await payBank(name: 'School fees');

        expect(
          payments.receiveMessage(bankMessage(name: 'AHACU CBC')),
          MessageResult.applied,
        );
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
      });

      test('someone else\'s text after it\'s settled is new money', () async {
        await payBank();
        payments.receiveMessage(bankMessage());

        expect(
          payments.receiveMessage(
            bankMessage(
              name: 'OTHER HOLDER',
              id: '10000000002',
              at: '2026-11-05T19:30:00.000+02:00',
            ),
          ),
          // Not taken for the first one's text again.
          isNot(MessageResult.duplicate),
        );
      });

      test('the name chooses between two that fit', () async {
        await payBank(name: 'School fees');
        final named = await payBank(name: 'Ahacu-CBC', account: '00012345679');

        expect(
          payments.receiveMessage(bankMessage(name: 'AHACU CBC')),
          MessageResult.applied,
        );
        expect(payments.get(named.id).status, PaymentStatus.confirmedByMessage);
      });

      for (final (label, message) in [
        ('another bank', bankMessage(bank: 'BPR BANK')),
        ('another amount', bankMessage(amount: '9000')),
      ]) {
        test('$label doesn\'t match', () async {
          final intent = await payBank();

          expect(payments.receiveMessage(message), MessageResult.needsPerson);
          expect(payments.get(intent.id).status.isPosted, isFalse);
        });
      }

      test('two it could be leave it to the person', () async {
        final first = await payBank();
        final second = await payBank(account: '00012345679');

        expect(
          payments.receiveMessage(bankMessage()),
          MessageResult.needsPerson,
        );
        expect(payments.get(first.id).status.isPosted, isFalse);
        expect(payments.get(second.id).status.isPosted, isFalse);
      });

      test('it can\'t settle a payment to a phone number', () async {
        final intent = await pay(amount: 10000);

        expect(
          payments.receiveMessage(bankMessage()),
          MessageResult.needsPerson,
        );
        expect(payments.get(intent.id).status.isPosted, isFalse);
      });

      test('the payment screen knows to wait for it', () async {
        final intent = await payBank();

        expect(payments.canSettleByMessage(intent.id), isTrue);
      });
    });

    test('the watcher reads what\'s showing and what arrives', () async {
      final messages = _FakeMessages();
      final watcher = MessageWatcher(messages, payments);
      final first = await pay();
      messages.showing = [sentMessage()];

      await watcher.check();
      expect(payments.get(first.id).status, PaymentStatus.confirmedByMessage);
    });

    test('no notification access does nothing', () async {
      final messages = _FakeMessages()..failsToRead = true;
      final intent = await pay();

      await MessageWatcher(messages, payments).check();

      expect(payments.get(intent.id).status.isPosted, isFalse);
    });

    test('the watcher reads texts from the inbox, then says so', () async {
      final messages = _FakeInbox()..failsToRead = true;
      final intent = await pay();
      messages.unread = [_text(sentMessage())];

      await MessageWatcher(messages, payments).check();

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(messages.acknowledged, 1);
    });

    test(
      'a text seen in the inbox and as a notification counts once',
      () async {
        final messages = _FakeInbox();
        final intent = await pay();
        messages
          ..showing = [sentMessage()]
          ..unread = [_text(sentMessage())];

        await MessageWatcher(messages, payments).check();

        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        // The opening balance and the one payment.
        expect(ledger.activities(), hasLength(2));
      },
    );

    test('an inbox that can\'t be read isn\'t marked as read', () async {
      final messages = _FakeInbox()..failsToReadInbox = true;

      await MessageWatcher(messages, payments).check();

      expect(messages.acknowledged, 0);
    });

    group('waiting on the status screen', () {
      Future<String> open(
        WidgetTester tester, {
        bool enabled = true,
        bool sms = false,
        String number = '250788123456',
        Duration wait = const Duration(seconds: 90),
      }) async {
        final messages = (sms ? _FakeInbox() : _FakeMessages())
          ..enabled = enabled;
        final intent = await tester.runAsync(() async {
          final created = payments.create(
            PaymentRequest(
              sourceAccountId: wallet,
              destinationKind: DestinationKind.phone,
              destinationIdentifier: number,
              amountMinor: 500,
            ),
            clientKey: 'screen-$number',
          );
          return payments.send(created.id);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            home: PaymentStatusScreen(
              payments: payments,
              intentId: intent!.id,
              messages: messages,
              messageWait: wait,
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();
        return intent.id;
      }

      // The banknote travelling between the phones, in place of a spinner.
      final loader = find.byKey(const ValueKey('cash-in-flight'));
      const waiting = 'Waiting for confirmation';
      const question = 'Did the payment go through?';

      testWidgets('it shows a loader, then Payment confirmed', (tester) async {
        final id = await open(tester);

        expect(loader, findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text(waiting), findsOneWidget);
        expect(find.text('Yes, it went through'), findsNothing);

        payments.receiveMessage(sentMessage());
        await tester.pumpAndSettle();

        expect(loader, findsNothing);
        expect(find.byKey(const ValueKey('done-badge')), findsOneWidget);
        expect(find.text('Payment confirmed'), findsOneWidget);
        expect(find.text('Sent'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);
        expect(payments.get(id).status, PaymentStatus.confirmedByMessage);
      });

      testWidgets('with SMS access alone it waits for the message', (
        tester,
      ) async {
        final id = await open(tester, enabled: false, sms: true);

        expect(loader, findsOneWidget);
        expect(find.text(waiting), findsOneWidget);

        payments.receiveMessage(sentMessage());
        await tester.pumpAndSettle();

        expect(find.text('Payment confirmed'), findsOneWidget);
        expect(payments.get(id).status, PaymentStatus.confirmedByMessage);
      });

      testWidgets('with no notification access it just asks', (tester) async {
        await open(tester, enabled: false);

        expect(loader, findsNothing);
        expect(find.text(question), findsOneWidget);
      });

      testWidgets('an Airtel number through eKash waits for the text too', (
        tester,
      ) async {
        final id = await open(tester, number: '250728123456');

        expect(loader, findsOneWidget);
        expect(find.text(question), findsNothing);

        payments.receiveMessage(airtelMessage(amount: '500'));
        await tester.pumpAndSettle();

        expect(find.text('Payment confirmed'), findsOneWidget);
        expect(payments.get(id).status, PaymentStatus.confirmedByMessage);
      });

      /// Lets the wait run out.
      Future<void> waitLong(WidgetTester tester) async {
        await tester.pump(const Duration(seconds: 91));
        await tester.pump(const Duration(milliseconds: 500));
      }

      testWidgets('with no message in time, it offers what to do', (
        tester,
      ) async {
        await open(tester);

        await tester.pump(const Duration(seconds: 89));
        expect(loader, findsOneWidget);
        expect(find.text('Resend request'), findsNothing);
        expect(find.text('Answer myself'), findsNothing);

        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 500));

        // Still waiting, with the two ways out.
        expect(loader, findsOneWidget);
        expect(find.text('No message yet'), findsOneWidget);
        expect(find.text('Resend request'), findsOneWidget);
        expect(find.text('Answer myself'), findsOneWidget);
      });

      testWidgets('it waits 90 seconds by default', (tester) async {
        expect(
          PaymentStatusScreen(payments: payments, intentId: 'x').messageWait,
          const Duration(seconds: 90),
        );
      });

      testWidgets('opened again, it counts on from when it was sent', (
        tester,
      ) async {
        final id = await open(tester);
        expect(find.text('Expires in 1:30'), findsOneWidget);

        // The person went to another screen for 30 seconds.
        await tester.pumpWidget(const SizedBox());
        now = now.add(const Duration(seconds: 30));
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            home: PaymentStatusScreen(
              payments: payments,
              intentId: id,
              messages: _FakeMessages()..enabled = true,
              messageWait: const Duration(seconds: 90),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Expires in 1:00'), findsOneWidget);

        // Back after the wait ran out: the ways out show straight away.
        await tester.pumpWidget(const SizedBox());
        now = now.add(const Duration(minutes: 2));
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            home: PaymentStatusScreen(
              payments: payments,
              intentId: id,
              messages: _FakeMessages()..enabled = true,
              messageWait: const Duration(seconds: 90),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text('Resend request'), findsOneWidget);
      });

      testWidgets('coming back doesn\'t change the time left', (tester) async {
        await open(tester);
        expect(find.text('Expires in 1:30'), findsOneWidget);

        await tester.pump(const Duration(seconds: 30));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();

        expect(find.text('Expires in 1:00'), findsOneWidget);
      });

      testWidgets('it counts down', (tester) async {
        await open(tester, wait: const Duration(minutes: 5));
        expect(find.text('Expires in 5:00'), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));

        expect(find.text('Expires in 4:58'), findsOneWidget);
      });

      testWidgets('a phone payment goes to a phone, a bank one to a bank', (
        tester,
      ) async {
        await open(tester);
        expect(find.byKey(const ValueKey('destination-bank')), findsNothing);

        final intent = await tester.runAsync(() async {
          final beneficiary = ledger.beneficiaries.add(
            name: 'Test Person',
            partyType: PartyType.person,
            kind: DestinationKind.bankAccount,
            provider: 'I&M Bank',
            identifier: '00012345678',
          );
          final created = payments.create(
            PaymentRequest(
              sourceAccountId: wallet,
              destinationKind: DestinationKind.bankAccount,
              destinationIdentifier: '00012345678',
              amountMinor: 1000,
              beneficiaryId: beneficiary,
              recipientName: 'Test Person',
              destinationProvider: 'I&M Bank',
            ),
            clientKey: 'screen-bank',
          );
          return payments.send(created.id);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            home: PaymentStatusScreen(
              key: const ValueKey('bank-payment'),
              payments: payments,
              intentId: intent!.id,
              messages: _FakeMessages(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const ValueKey('destination-bank')), findsOneWidget);
        expect(loader, findsOneWidget);

        payments.receiveMessage(bankMessage(amount: '1000', bank: 'IMBANK'));
        await tester.pumpAndSettle();

        expect(find.text('Payment confirmed'), findsOneWidget);
        expect(find.byKey(const ValueKey('done-badge')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('it shows the mockup\'s parts', (tester) async {
        tester.view.physicalSize = const Size(411, 917);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await open(tester);

        expect(find.text('Didn\'t receive the message?'), findsOneWidget);
        expect(find.text('Resend request'), findsNothing);
        expect(find.text('Answer myself'), findsNothing);
        expect(find.text('MoMo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('resending asks first, then dials again', (tester) async {
        final id = await open(tester);
        await waitLong(tester);

        await tester.tap(find.text('Resend request'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Dial again?'), findsOneWidget);
        expect(dialer.opened, hasLength(1));

        await tester.tap(find.text('It didn\'t go, dial again'));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(dialer.opened, hasLength(2));
        expect(loader, findsOneWidget);
        expect(payments.get(id).status.isPosted, isFalse);
      });

      testWidgets('going back from resending dials nothing', (tester) async {
        await open(tester);
        await waitLong(tester);

        await tester.tap(find.text('Resend request'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Go back'));
        await tester.pump(const Duration(milliseconds: 400));

        expect(dialer.opened, hasLength(1));
        expect(loader, findsOneWidget);
      });

      testWidgets('the person can stop waiting and answer', (tester) async {
        final id = await open(tester);
        await waitLong(tester);

        await tester.tap(find.text('Answer myself'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Yes, it went through'));
        await tester.pumpAndSettle();

        expect(payments.get(id).status, PaymentStatus.userReportedCompleted);
      });

      testWidgets('a message after the wait still confirms it', (tester) async {
        await open(tester, wait: const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('No message yet'), findsOneWidget);

        payments.receiveMessage(sentMessage());
        await tester.pumpAndSettle();

        expect(find.text('Payment confirmed'), findsOneWidget);
      });
    });

    testWidgets('the screen moves on by itself when the message comes', (
      tester,
    ) async {
      final intent = await tester.runAsync(pay);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: PaymentStatusScreen(payments: payments, intentId: intent!.id),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Did the payment go through?'), findsOneWidget);

      payments.receiveMessage(sentMessage());
      await tester.pumpAndSettle();

      expect(find.text('Payment confirmed'), findsOneWidget);
      expect(find.text('Yes, it went through'), findsNothing);
    });

    testWidgets('the phone vibrates the moment the message is recognised', (
      tester,
    ) async {
      final haptics = _RecordingHaptics();
      final intent = await tester.runAsync(pay);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: PaymentStatusScreen(
            payments: payments,
            intentId: intent!.id,
            haptics: haptics,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(haptics.identified, 0);

      payments.receiveMessage(sentMessage());
      await tester.pumpAndSettle();
      expect(haptics.identified, 1);

      // The same text again changes nothing more.
      payments.receiveMessage(sentMessage());
      await tester.pumpAndSettle();
      expect(haptics.identified, 1);
    });
  });
}

/// Counts vibrations instead of making them.
class _RecordingHaptics extends Haptics {
  int identified = 0;

  @override
  Future<void> messageIdentified() async => identified++;
}
