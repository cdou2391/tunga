import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/payments/payment_status.dart';
import 'package:ranga/payments/rails/ussd_profiles.dart';
import 'package:ranga/payments/rails/ussd_rail.dart';

import '../support/test_database.dart';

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

    test('has no code for a merchant yet', () {
      expect(
        mtnMoMoProfile.codeFor(
          kind: DestinationKind.merchantCode,
          identifier: '12345',
          amount: 5000,
        ),
        isNull,
      );
    });
  });

  group('MTN MoMo fees', () {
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
      expect(
        mtnMoMoProfile.feeFor(
          kind: DestinationKind.merchantCode,
          identifier: '12345',
          amount: 5000,
        ),
        isNull,
      );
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

    test('refuses what it can\'t pay, and says why', () {
      expect(
        rail.check(request(), provider: 'Airtel Money', currency: 'RWF').reason,
        contains('Airtel Money'),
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
        contains('merchant'),
      );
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
