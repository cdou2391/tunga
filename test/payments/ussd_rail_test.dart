import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/airtel_messages.dart';
import 'package:tunga/payments/rails/ussd_profiles.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';

import '../support/test_database.dart';

/// Chooses the SIM, as on a phone with two.
class _FakeSimDialer implements UssdDialer, SimDialer {
  SimDial result = SimDial.opened;
  final List<(String, String)> opened = [];

  @override
  Future<bool> open(String code) => throw StateError('should choose the SIM');

  @override
  Future<SimDial> openOn(String code, {required String network}) async {
    opened.add((code, network));
    return result;
  }
}

class _FakeDialer implements UssdDialer {
  bool opens = true;
  Object? error;
  final List<String> opened = [];

  @override
  Future<bool> open(String code) async {
    final failure = error;
    if (failure != null) throw failure;
    opened.add(code);
    return opens;
  }
}

void main() {
  group('the MTN MoMo profile', () {
    String? code(String identifier, int amount) => mtnMoMoProfile.codeFor(
      kind: DestinationKind.phone,
      identifier: identifier,
      amount: amount,
    );

    test('sends to MTN numbers through the first menu', () {
      expect(code('250788123456', 5000), '*182*1*1*0788123456*5000#');
      expect(code('250798123456', 1), '*182*1*1*0798123456*1#');
    });

    test('sends to other providers through the second menu', () {
      expect(code('250728123456', 1000), '*182*1*2*0728123456*1000#');
      expect(code('250738123456', 1000), '*182*1*2*0738123456*1000#');
    });

    test('only ever puts a real number in the code', () {
      for (final identifier in [
        '0788123456',
        '250788123456#*',
        '*182#',
        '250758123456',
        '',
      ]) {
        expect(code(identifier, 5000), isNull, reason: identifier);
      }
      expect(code('250788123456', 0), isNull);
      expect(code('250788123456', -5), isNull);
    });

    test('sends to a bank account through the second menu', () {
      String? bank(String identifier, int amount) => mtnMoMoProfile.codeFor(
        kind: DestinationKind.bankAccount,
        identifier: identifier,
        amount: amount,
      );

      expect(bank('4012345678', 5000), '*182*1*2*4012345678*5000#');
      // The first digit stays, and a phone's layout doesn't apply.
      expect(bank('004012345', 5000), '*182*1*2*004012345*5000#');
      expect(bank('250788123456', 5000), '*182*1*2*250788123456*5000#');
    });

    test('only ever puts digits from a bank account in the code', () {
      for (final identifier in ['40123#', '*182#', '12 34', '']) {
        expect(
          mtnMoMoProfile.codeFor(
            kind: DestinationKind.bankAccount,
            identifier: identifier,
            amount: 5000,
          ),
          isNull,
          reason: identifier,
        );
      }
    });

    test('charges the flat fee to a bank account, at any amount', () {
      for (final amount in [1000, 150001, 10000000]) {
        expect(
          mtnMoMoProfile.feeFor(
            kind: DestinationKind.bankAccount,
            identifier: '250788123456',
            amount: amount,
          ),
          20,
        );
      }
    });

    test('pays a merchant through its own menu, code then amount', () {
      String? merchant(String identifier, int amount) => mtnMoMoProfile.codeFor(
        kind: DestinationKind.merchantCode,
        identifier: identifier,
        amount: amount,
      );

      expect(merchant('12345', 500), '*182*8*1*12345*500#');
      // A code keeps its leading zeros, and can be any length.
      expect(merchant('000123', 500), '*182*8*1*000123*500#');
      expect(
        merchant('12345678901234567', 500),
        '*182*8*1*12345678901234567*500#',
      );
      expect(merchant('12345', 0), isNull);
      for (final identifier in ['123#', '*182#', '12 34', '']) {
        expect(merchant(identifier, 500), isNull, reason: identifier);
      }
    });
  });

  group('the Airtel Money profile', () {
    String? code(DestinationKind kind, String identifier, int amount) =>
        airtelMoneyProfile.codeFor(
          kind: kind,
          identifier: identifier,
          amount: amount,
        );

    test('sends to Airtel numbers through the first menu', () {
      expect(
        code(DestinationKind.phone, '250728123456', 1000),
        '*182*1*1*0728123456*1000#',
      );
      expect(
        code(DestinationKind.phone, '250738123456', 1000),
        '*182*1*1*0738123456*1000#',
      );
    });

    test('sends to MoMo numbers and banks through eKash', () {
      expect(
        code(DestinationKind.phone, '250788123456', 1000),
        '*182*1*2*0788123456*1000#',
      );
      expect(
        code(DestinationKind.bankAccount, '000400012345678', 1000),
        '*182*1*2*000400012345678*1000#',
      );
    });

    test('can\'t pay merchants yet', () {
      expect(code(DestinationKind.merchantCode, '12345', 1000), isNull);
    });

    test('buys airtime for yourself and for another number', () {
      expect(
        code(DestinationKind.airtime, airtimeForSelf, 1000),
        '*182*2*1*1000#',
      );
      expect(
        code(DestinationKind.airtime, '250728123456', 500),
        '*182*2*2*0728123456*500#',
      );
      expect(code(DestinationKind.airtime, 'not a number', 500), isNull);
    });

    test('eKash costs 20; to Airtel numbers it follows Airtel\'s bands', () {
      int? fee(DestinationKind kind, String identifier, [int amount = 1000]) =>
          airtelMoneyProfile.feeFor(
            kind: kind,
            identifier: identifier,
            amount: amount,
          );
      expect(fee(DestinationKind.phone, '250788123456'), 20);
      expect(fee(DestinationKind.bankAccount, '000400012345678'), 20);
      for (final (amount, expected) in [
        (1, 10),
        (1000, 10),
        (1001, 50),
        (10000, 50),
        (10001, 125),
        (150000, 125),
        (150001, 750),
        (2000000, 750),
        (2000001, null),
      ]) {
        expect(
          fee(DestinationKind.phone, '250728123456', amount),
          expected,
          reason: '$amount',
        );
      }
    });
  });

  group('MTN MoMo fees', () {
    test('airtime for yourself and for another number', () {
      String? airtime(String identifier, int amount) => mtnMoMoProfile.codeFor(
        kind: DestinationKind.airtime,
        identifier: identifier,
        amount: amount,
      );

      expect(airtime(airtimeForSelf, 1000), '*182*2*1*1*1*1000#');
      expect(airtime('250788123456', 500), '*182*2*1*1*2*500*0788123456#');
      expect(airtime('250728123456', 500), '*182*2*1*1*2*500*0728123456#');
      expect(airtime('not a number', 500), isNull);
      expect(airtime(airtimeForSelf, 0), isNull);
      expect(
        mtnMoMoProfile.feeFor(
          kind: DestinationKind.airtime,
          identifier: airtimeForSelf,
          amount: 1000,
        ),
        0,
      );
    });

    int? fee(String identifier, int amount) => mtnMoMoProfile.feeFor(
      kind: DestinationKind.phone,
      identifier: identifier,
      amount: amount,
    );

    test('to an MTN number follow the bands, at both edges of each', () {
      const expected = {
        1: 20,
        1000: 20,
        1001: 100,
        10000: 100,
        10001: 250,
        150000: 250,
        150001: 1500,
        2000000: 1500,
        2000001: 3000,
        5000000: 3000,
        5000001: 5000,
        10000000: 5000,
      };
      expected.forEach((amount, value) {
        expect(fee('250788123456', amount), value, reason: '$amount');
      });
    });

    test('to another provider are 20 at any amount', () {
      for (final amount in [1, 1001, 150001, 5000001, 10000000]) {
        expect(fee('250728123456', amount), 20, reason: '$amount');
      }
    });

    test('are unknown, not zero, where the prices stop or nothing can go', () {
      expect(fee('250788123456', 10000001), isNull);
      expect(fee('250728123456', 10000001), isNull);
      expect(fee('250788123456', 0), isNull);
      expect(fee('250758123456', 5000), isNull);
    });

    test('paying a merchant and buying airtime are free', () {
      int? free(DestinationKind kind, String identifier) => mtnMoMoProfile
          .feeFor(kind: kind, identifier: identifier, amount: 5000);

      expect(free(DestinationKind.merchantCode, '12345'), 0);
      expect(free(DestinationKind.airtime, airtimeForSelf), 0);
      expect(free(DestinationKind.airtime, '250788123456'), 0);
      // Still nothing to say about what can't be dialled.
      expect(free(DestinationKind.merchantCode, '123#'), isNull);
      expect(free(DestinationKind.airtime, 'not a number'), isNull);
    });
  });

  group('the rail', () {
    late _FakeDialer dialer;
    late UssdRail rail;

    PaymentRequest request({
      DestinationKind kind = DestinationKind.phone,
      String identifier = '250788123456',
    }) => PaymentRequest(
      sourceAccountId: 'source',
      destinationKind: kind,
      destinationIdentifier: identifier,
      amountMinor: 5000,
    );

    setUp(() {
      dialer = _FakeDialer();
      rail = UssdRail(dialer);
    });

    test('accepts an MTN MoMo payment to a phone number', () {
      expect(
        rail.check(request(), provider: 'MTN MoMo', currency: 'RWF').canPay,
        isTrue,
      );
    });

    test('pays an MTN merchant, but not another provider\'s', () {
      PaymentRequest merchant(String? provider) => PaymentRequest(
        sourceAccountId: 'source',
        destinationKind: DestinationKind.merchantCode,
        destinationIdentifier: '12345',
        destinationProvider: provider,
        amountMinor: 500,
      );

      for (final provider in [null, 'MTN MoMo']) {
        expect(
          rail
              .check(merchant(provider), provider: 'MTN MoMo', currency: 'RWF')
              .canPay,
          isTrue,
        );
      }
      expect(
        rail
            .check(
              merchant('Airtel Money'),
              provider: 'MTN MoMo',
              currency: 'RWF',
            )
            .reason,
        contains('MTN MoMo merchant codes'),
      );
      expect(
        rail.describeMethod('MTN MoMo', merchant(null)),
        'MTN MoMo via USSD',
      );
    });

    test('refuses what it can\'t pay, and says why', () {
      expect(
        rail.check(request(), provider: 'Other Wallet', currency: 'RWF').reason,
        contains('Other Wallet'),
      );
      expect(
        rail.check(request(), provider: 'MTN MoMo', currency: 'USD').reason,
        contains('RWF'),
      );
      expect(
        rail
            .check(
              request(kind: DestinationKind.merchantCode, identifier: '12345'),
              provider: 'MTN MoMo',
              currency: 'RWF',
            )
            .reason,
        isNull,
      );
      expect(
        rail
            .check(
              request(kind: DestinationKind.bankAccount, identifier: '4012345'),
              provider: 'MTN MoMo',
              currency: 'RWF',
            )
            .reason,
        isNull,
      );
      expect(
        rail.describeMethod(
          'MTN MoMo',
          request(kind: DestinationKind.bankAccount, identifier: '4012345'),
        ),
        'eKash via USSD',
      );
      expect(
        rail.describeMethod('MTN MoMo', request(identifier: '250728123456')),
        'eKash via USSD',
      );
      expect(rail.describeMethod('MTN MoMo', request()), 'MTN MoMo via USSD');
      expect(
        rail
            .check(
              request(identifier: '250758123456'),
              provider: 'MTN MoMo',
              currency: 'RWF',
            )
            .canPay,
        isFalse,
      );
    });
  });

  group('through the orchestrator', () {
    late TestDatabase database;
    late Ledger ledger;
    late String wallet;
    late _FakeDialer dialer;
    late PaymentOrchestrator payments;
    final now = DateTime.utc(2026, 11, 5, 12);

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now);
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
        now: () => now,
      );
    });

    tearDown(() => database.dispose());

    PaymentIntent create() => payments.create(
      PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.phone,
        destinationIdentifier: '250728123456',
        recipientName: 'Annette',
        amountMinor: 5000,
      ),
      clientKey: 'key',
    );

    test('opens the right code, and posts nothing until reported', () async {
      final intent = create();

      final sent = await payments.send(intent.id);

      expect(dialer.opened, ['*182*1*2*0728123456*5000#']);
      expect(sent.status, PaymentStatus.submitted);
      expect(ledger.balanceOf(wallet), 100000);
      expect(
        database.db.select('SELECT * FROM payment_attempts').single['rail'],
        'ussd',
      );

      expect(
        payments.returnedFromRail(intent.id).status,
        PaymentStatus.awaitingConfirmation,
      );
      expect(ledger.balanceOf(wallet), 100000);

      payments.reportCompleted(intent.id);
      expect(ledger.balanceOf(wallet), 94980);
    });

    group('from Airtel Money', () {
      late String airtel;

      setUp(() {
        airtel = ledger.createAccount(
          name: 'Airtel',
          type: TrackedAccountType.mobileWallet,
          institution: 'Airtel Money',
          fundingProvider: 'Airtel Money',
          maskedIdentifier: '4058',
          openingBalanceMinor: 20000,
        );
      });

      // Made up, in the format of Airtel Money's real text.
      String sentText({
        String to = '0788123456',
        String id = 'MP261105.1400.E02821',
      }) =>
          '*165* TID $id*S* Money successfully sent to TEST PERSON $to in MTN . '
          'Amt 1,000. CHARGES Rwf 20. NEW BAL is Rwf 18980.. *EN#';

      Future<PaymentIntent> pay(String number) async {
        final intent = payments.create(
          PaymentRequest(
            sourceAccountId: airtel,
            destinationKind: DestinationKind.phone,
            destinationIdentifier: number,
            recipientName: 'Test Person',
            amountMinor: 1000,
          ),
          clientKey: 'airtel-$number',
        );
        return payments.send(intent.id);
      }

      test('dials Airtel\'s codes', () async {
        await pay('250788123456');
        await pay('250728123456');

        expect(dialer.opened, [
          '*182*1*2*0788123456*1000#',
          '*182*1*1*0728123456*1000#',
        ]);
      });

      test('Airtel\'s text confirms it, with the fee', () async {
        final intent = await pay('250788123456');

        expect(payments.receiveMessage(sentText()), MessageResult.applied);
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.balanceOf(airtel), 20000 - 1020);
        expect(ledger.balanceOf(wallet), 100000);
      });

      test('Airtel\'s airtime text confirms airtime bought', () async {
        final intent = await payments.send(
          payments
              .create(
                PaymentRequest(
                  sourceAccountId: airtel,
                  destinationKind: DestinationKind.airtime,
                  destinationIdentifier: airtimeForSelf,
                  recipientName: 'Airtime',
                  amountMinor: 1000,
                ),
                clientKey: 'airtel-airtime',
              )
              .id,
        );
        expect(dialer.opened, ['*182*2*1*1000#']);

        expect(
          payments.receiveMessage(
            '*149*TID:RC261105.1400.Q05117*S* Airtime of Rwf 1000 succeeded '
            'to 735123456 .Your New Balance Rwf 19000 *EN#',
          ),
          MessageResult.applied,
        );
        expect(
          payments.get(intent.id).status,
          PaymentStatus.confirmedByMessage,
        );
        expect(ledger.balanceOf(airtel), 19000);
      });

      group('to a bank through eKash', () {
        // Made up, in the format of Airtel Money's real text: the bank where
        // the network goes, and the holder's phone with a +.
        String bankText({String bank = 'Bank of Kigali Plc'}) =>
            '*165* TID MP261105.1400.E08048*S* Money successfully sent to '
            'TEST PERSON +250788123456 in $bank . Amt 1,000. CHARGES Rwf 20. '
            'NEW BAL is Rwf 18980.. *EN#';

        // A bank payment is matched by the bank saved with who it's for.
        Future<PaymentIntent> payBank() => payments.send(
          payments
              .create(
                PaymentRequest(
                  sourceAccountId: airtel,
                  destinationKind: DestinationKind.bankAccount,
                  destinationIdentifier: '4012345678',
                  beneficiaryId: ledger.beneficiaries.add(
                    name: 'Test Person',
                    partyType: PartyType.person,
                    kind: DestinationKind.bankAccount,
                    provider: 'Bank of Kigali',
                    identifier: '4012345678',
                  ),
                  destinationProvider: 'Bank of Kigali',
                  recipientName: 'Test Person',
                  amountMinor: 1000,
                ),
                clientKey: 'airtel-bank',
              )
              .id,
        );

        test('reads the bank and name, and not the phone as a wallet', () {
          final movement = readAirtelMovement(bankText())!;
          expect(movement.isOutgoing, isTrue);
          expect(movement.amount, 1000);
          expect(movement.fee, 20);
          expect(movement.counterpartyName, 'TEST PERSON');
          expect(movement.counterpartyBank, 'Bank of Kigali');
          expect(movement.counterpartyNumber, isNull);
          expect(movement.balanceMinor, 18980);

          final facts = readAirtelSent(bankText())!;
          expect(facts.destinationBank, 'Bank of Kigali');
          expect(facts.destinationIdentifier, isNull);
          expect(facts.recipientName, 'TEST PERSON');
          expect(facts.feeMinor, 20);
          expect(facts.fromProvider, 'Airtel Money');
        });

        test('Airtel\'s text confirms it, with the fee', () async {
          final intent = await payBank();
          expect(dialer.opened, ['*182*1*2*4012345678*1000#']);

          expect(payments.receiveMessage(bankText()), MessageResult.applied);
          expect(
            payments.get(intent.id).status,
            PaymentStatus.confirmedByMessage,
          );
          expect(ledger.balanceOf(airtel), 20000 - 1020);
        });

        test('a text about another bank doesn\'t confirm it', () async {
          final intent = await payBank();

          payments.receiveMessage(bankText(bank: 'Equity Bank Rwanda Plc'));

          expect(payments.get(intent.id).status.isPosted, isFalse);
        });
      });

      test('Airtel\'s text doesn\'t confirm a MoMo payment', () async {
        final momo = payments.create(
          PaymentRequest(
            sourceAccountId: wallet,
            destinationKind: DestinationKind.phone,
            destinationIdentifier: '250788123456',
            amountMinor: 1000,
          ),
          clientKey: 'momo',
        );
        await payments.send(momo.id);

        payments.receiveMessage(sentText());

        expect(payments.get(momo.id).status.isPosted, isFalse);
      });

      test('to your own MoMo number, it\'s a transfer counted once', () async {
        ledger.updateAccount(
          accountId: wallet,
          name: 'MoMo',
          institution: 'MTN MoMo',
          maskedIdentifier: '3456',
        );
        final intent = await pay('250788123456');
        expect(payments.get(intent.id).destinationAccountId, wallet);

        payments.receiveMessage(sentText());
        // MoMo's own text about the money arriving.
        payments.receiveMessage(
          'You have received 1000 RWF from TEST PERSON on your mobile money '
          'account at 2026-11-05 14:00:35. Message from Sender:TEST PERSON,'
          'AcctId:XXXXXX058,FSP:Airtel. Your new balance:101000 RWF. Financial '
          'Transaction Id: 40000000010.',
        );

        expect(ledger.balanceOf(airtel), 20000 - 1020);
        expect(ledger.balanceOf(wallet), 101000);
      });
    });

    group('with two SIMs', () {
      late _FakeSimDialer simDialer;

      setUp(() {
        simDialer = _FakeSimDialer();
        payments = PaymentOrchestrator(
          database.db,
          ledger,
          RailRegistry([UssdRail(simDialer)]),
          now: () => now,
        );
      });

      test('it dials through the wallet\'s own SIM', () async {
        final sent = await payments.send(create().id);

        expect(simDialer.opened, [('*182*1*2*0728123456*5000#', 'MTN MoMo')]);
        expect(sent.status, PaymentStatus.submitted);
      });

      test(
        'with no SIM for the wallet, it doesn\'t start, and says why',
        () async {
          simDialer.result = SimDial.noSim;

          final sent = await payments.send(create().id);

          expect(sent.status, PaymentStatus.failed);
          expect(
            payments.whyNotStarted(sent.id),
            contains('no SIM for this wallet'),
          );
          expect(ledger.balanceOf(wallet), 100000);
        },
      );

      test('if it can\'t choose the SIM, it says how to fix it', () async {
        simDialer.result = SimDial.noChoice;

        final sent = await payments.send(create().id);

        expect(sent.status, PaymentStatus.failed);
        expect(payments.whyNotStarted(sent.id), contains('SIM for calls'));
      });

      test('a plain failure gives no reason of its own', () async {
        simDialer.result = SimDial.failed;

        final sent = await payments.send(create().id);

        expect(sent.status, PaymentStatus.failed);
        expect(payments.whyNotStarted(sent.id), isNull);
      });
    });

    test('the fee is previewed, saved, and posted as a fee', () async {
      final request = PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.phone,
        destinationIdentifier: '250788123456',
        amountMinor: 5000,
      );

      expect(payments.preview(request).feeMinor, 100);

      final intent = payments.create(request, clientKey: 'fee');
      expect(intent.knownFeeMinor, 100);

      await payments.send(intent.id);
      payments.returnedFromRail(intent.id);
      payments.reportCompleted(intent.id);

      expect(ledger.balanceOf(wallet), 94900);
      expect(
        ledger
            .activities()
            .first
            .lines
            .where((line) => line.isFee)
            .single
            .amountMinor,
        -100,
      );
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('a fee someone already knows wins over the prices', () {
      final request = PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.phone,
        destinationIdentifier: '250788123456',
        amountMinor: 5000,
        knownFeeMinor: 0,
      );

      expect(payments.preview(request).feeMinor, 0);
      expect(payments.create(request, clientKey: 'known').knownFeeMinor, 0);
    });

    test('an amount above the prices has an unknown fee', () {
      final request = PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.phone,
        destinationIdentifier: '250788123456',
        amountMinor: 10000001,
      );

      expect(payments.preview(request).feeMinor, isNull);
      expect(payments.create(request, clientKey: 'big').knownFeeMinor, isNull);
    });

    test('a dialer that can\'t open is a certain failure', () async {
      dialer.opens = false;

      final sent = await payments.send(create().id);

      expect(sent.status, PaymentStatus.failed);
      expect(ledger.balanceOf(wallet), 100000);
    });

    test('an error from the phone is unknown, not failed', () async {
      dialer.error = PlatformException(code: 'lost');

      final sent = await payments.send(create().id);

      expect(sent.status, PaymentStatus.awaitingConfirmation);
    });
  });
}
