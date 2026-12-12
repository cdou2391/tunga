import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/bk_app_rail.dart';
import 'package:tunga/payments/rails/bk_link.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  final codes = <String>[];

  @override
  Future<bool> open(String code) async {
    codes.add(code);
    return true;
  }
}

class _Launcher implements BkAppLauncher {
  final opened = <BkTransferLink>[];
  BkAppLaunch next = BkAppLaunch.opened;

  @override
  Future<BkAppLaunch> open(BkTransferLink link) async {
    opened.add(link);
    return next;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Made up, in BK's formats. Never real accounts.
  const payee = '000400000000001';
  const ownDigits = '1234';
  final now = DateTime.parse('2026-11-27T16:25:00+02:00');

  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late _Launcher launcher;
  late _Dialer dialer;
  late String bk;
  late String momo;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    bk = ledger.createAccount(
      name: 'BK current',
      type: TrackedAccountType.bank,
      institution: 'Bank of Kigali',
      maskedIdentifier: ownDigits,
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 1, 1),
    );
    momo = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
      openedAt: DateTime(2026, 1, 1),
    );
    launcher = _Launcher();
    dialer = _Dialer();
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(dialer), BkAppRail(launcher)]),
      now: () => now,
    );
  });
  tearDown(() => database.dispose());

  PaymentRequest request({
    String? source,
    String to = payee,
    int amount = 10000,
    DestinationKind kind = DestinationKind.bankAccount,
    String? bank = 'Bank of Kigali',
  }) => PaymentRequest(
    sourceAccountId: source ?? bk,
    destinationKind: kind,
    destinationIdentifier: to,
    destinationProvider: bank,
    amountMinor: amount,
    recipientName: 'TEST PERSON',
  );

  Future<PaymentIntent> sent({int amount = 10000, String key = 'one'}) async {
    final intent = payments.create(request(amount: amount), clientKey: key);
    await payments.send(intent.id);
    return payments.returnedFromRail(intent.id);
  }

  /// BK's text after a transfer, in its format.
  String transferText({
    String to = payee,
    String amount = '10,000',
    String reference = 'FTCM00000TEST',
    String time = '4:27 PM',
  }) =>
      'TRANSFER - BK Credited account: $to Debited account: 00040000000$ownDigits '
      'Amount: RWF $amount Transaction Charge: RWF 0 Event #: $reference '
      'Status: COMPLETED Date: 11/27/26, $time';

  /// BK's alert on the account the money left, in its format.
  String alertText({
    String digits = ownDigits,
    String amount = '10,000',
    String reference = 'FT00000TEST',
  }) =>
      'Dear TEST PERSON, your account ********$digits has been debited '
      'RWF$amount. Ref: $reference on 27-11-2026 16:27:30. Txn Description: '
      'Test. Txn Charge: RWF0. Notification Charge: RWF0.';

  int spent() => 500000 - ledger.balanceOf(bk);

  group('a Bank of Kigali account', () {
    test('pays through BK Mobile, as a MoMo wallet pays through USSD', () {
      expect(ledger.account(bk).fundingProvider, 'Bank of Kigali');
      expect(ledger.account(momo).fundingProvider, 'MTN MoMo');
    });

    test('only in francs, and only a current account', () {
      final dollars = ledger.createAccount(
        name: 'BK dollars',
        type: TrackedAccountType.bank,
        currency: 'USD',
        institution: 'Bank of Kigali',
        openingBalanceMinor: 0,
      );
      final card = ledger.createAccount(
        name: 'BK card',
        type: TrackedAccountType.creditCard,
        institution: 'Bank of Kigali',
        openingBalanceMinor: 0,
        creditLimitMinor: 100000,
      );
      final other = ledger.createAccount(
        name: 'Other bank',
        type: TrackedAccountType.bank,
        institution: 'Equity Bank',
        openingBalanceMinor: 0,
      );

      for (final id in [dollars, card, other]) {
        expect(ledger.account(id).fundingProvider, isNull);
      }
    });

    test('stops paying when it moves to another bank, and starts again', () {
      ledger.updateAccount(accountId: bk, name: 'BK', institution: 'I&M Bank');
      expect(ledger.account(bk).fundingProvider, isNull);

      ledger.updateAccount(
        accountId: bk,
        name: 'BK',
        institution: 'Bank of Kigali',
      );
      expect(ledger.account(bk).fundingProvider, 'Bank of Kigali');
    });
  });

  group('what it pays', () {
    test('another BK account, through BK Mobile, for free', () {
      final preview = payments.preview(request());

      expect(preview.provider, 'Bank of Kigali');
      expect(preview.method, 'BK Mobile');
      expect(preview.feeMinor, 0);
      expect(payments.create(request(), clientKey: 'fee').knownFeeMinor, 0);
      expect(preview.words.confirm, 'Continue to BK Mobile');
    });

    for (final (name, wrong) in <(String, PaymentRequest Function())>[
      (
        'a phone number',
        () => request(kind: DestinationKind.phone, to: '250788123456'),
      ),
      (
        'a merchant',
        () => request(kind: DestinationKind.merchantCode, to: '123456'),
      ),
      ('another bank', () => request(bank: 'Equity Bank')),
      ('a short account number', () => request(to: '12345')),
      ('an account number with letters', () => request(to: '00040000000000A')),
    ]) {
      test('not $name', () {
        expect(
          () => payments.preview(wrong()),
          throwsA(
            isA<PaymentException>().having(
              (e) => e.code,
              'code',
              PaymentErrorCode.noEligibleRail,
            ),
          ),
        );
      });
    }

    test('MoMo still pays through USSD', () async {
      final intent = payments.create(
        request(
          source: momo,
          kind: DestinationKind.phone,
          to: '250788123456',
          bank: null,
        ),
        clientKey: 'momo',
      );
      await payments.send(intent.id);

      expect(dialer.codes, hasLength(1));
      expect(launcher.opened, isEmpty);
    });
  });

  group('paying the account it comes from', () {
    Matcher refused() => throwsA(
      isA<PaymentException>().having(
        (e) => e.code,
        'code',
        PaymentErrorCode.sameAccount,
      ),
    );

    test('with its whole number saved, is refused', () {
      ledger.updateAccount(
        accountId: bk,
        name: 'BK current',
        institution: 'Bank of Kigali',
        maskedIdentifier: '0004 0000 0001 234',
      );
      final itself = request(to: '000400000001234');

      expect(() => payments.preview(itself), refused());
      expect(() => payments.create(itself, clientKey: 'self'), refused());
      expect(payments.preview(request()).maySourceItself, isNull);
    });

    test('with only its last digits saved, is asked about', () {
      final maybe = payments.preview(request(to: '000400000001234'));

      expect(maybe.maySourceItself, ownDigits);
      expect(payments.preview(request()).maySourceItself, isNull);
      // Someone else's may end the same way, so it can still be paid.
      expect(
        payments.create(request(to: '000400000001234'), clientKey: 'maybe'),
        isA<PaymentIntent>(),
      );
    });

    group('from MoMo', () {
      PaymentRequest toPhone(String number) => request(
        source: momo,
        kind: DestinationKind.phone,
        to: number,
        bank: null,
      );

      void save(String number) => ledger.updateAccount(
        accountId: momo,
        name: 'MoMo',
        institution: 'MTN MoMo',
        maskedIdentifier: number,
      );

      test('its own number is refused, however it was saved', () {
        save('0788 123 456');

        expect(() => payments.preview(toPhone('250788123456')), refused());
        expect(
          payments.preview(toPhone('250788654321')).maySourceItself,
          isNull,
        );
      });

      test('a number ending in its last digits is asked about', () {
        save('3456');

        expect(
          payments.preview(toPhone('250788123456')).maySourceItself,
          '3456',
        );
        expect(
          payments.preview(toPhone('250788123457')).maySourceItself,
          isNull,
        );
      });

      test('airtime for itself is fine', () {
        save('0788123456');

        expect(
          payments
              .preview(
                request(
                  source: momo,
                  kind: DestinationKind.airtime,
                  to: airtimeForSelf,
                  bank: null,
                ),
              )
              .maySourceItself,
          isNull,
        );
      });
    });
  });

  group('opening BK Mobile', () {
    test('with the account and amount, and nothing posted', () async {
      final intent = payments.create(request(), clientKey: 'one');
      await payments.send(intent.id);

      expect(
        launcher.opened.single.uri,
        '$payeeLink?amount=10000&currency=RWF',
      );
      expect(payments.get(intent.id).status, PaymentStatus.submitted);
      expect(spent(), 0);

      // Coming back from BK Mobile says nothing about how it ended.
      expect(
        payments.returnedFromRail(intent.id).status,
        PaymentStatus.awaitingConfirmation,
      );
      expect(spent(), 0);
    });

    test('a second tap opens it once', () async {
      final intent = payments.create(request(), clientKey: 'one');
      await Future.wait([payments.send(intent.id), payments.send(intent.id)]);
      payments.create(request(), clientKey: 'one');

      expect(launcher.opened, hasLength(1));
    });

    test('when it isn\'t on the phone, says so, and nothing moved', () async {
      launcher.next = BkAppLaunch.missing;
      final intent = payments.create(request(), clientKey: 'one');
      await payments.send(intent.id);

      expect(payments.get(intent.id).status, PaymentStatus.failed);
      expect(payments.lastAttemptCertainlyFailed(intent.id), isTrue);
      expect(
        payments.whyNotStarted(intent.id),
        contains('isn\'t on this phone'),
      );
      expect(spent(), 0);
    });

    test('an app that isn\'t Bank of Kigali\'s own isn\'t opened', () async {
      launcher.next = BkAppLaunch.untrusted;
      final intent = payments.create(request(), clientKey: 'one');
      await payments.send(intent.id);

      expect(payments.get(intent.id).status, PaymentStatus.failed);
      expect(
        payments.whyNotStarted(intent.id),
        contains('isn\'t Bank of Kigali'),
      );
    });

    test('its words are BK Mobile\'s, not USSD\'s', () async {
      final intent = await sent();

      expect(payments.wordsFor(intent.id).again, 'Open BK Mobile again');
      expect(payments.canSettleByMessage(intent.id), isTrue);
    });
  });

  group('BK\'s texts', () {
    test('the transfer text confirms it, posting once', () async {
      final intent = await sent();

      expect(payments.receiveMessage(transferText()), MessageResult.applied);

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(spent(), 10000);
      expect(payments.get(intent.id).knownFeeMinor, 0);
    });

    test('then the alert about the same transfer changes nothing', () async {
      await sent();
      payments.receiveMessage(transferText());

      expect(payments.receiveMessage(alertText()), MessageResult.duplicate);
      expect(spent(), 10000);
    });

    test('the alert first confirms it, and then the transfer text is the same '
        'money', () async {
      final intent = await sent();

      expect(payments.receiveMessage(alertText()), MessageResult.applied);
      expect(payments.receiveMessage(transferText()), MessageResult.duplicate);

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(spent(), 10000);
    });

    test('after the person said it went, a text only confirms it', () async {
      final intent = await sent();
      payments.reportCompleted(intent.id);
      expect(spent(), 10000);

      payments.receiveMessage(transferText());

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(spent(), 10000);
    });

    test('a transfer to another account isn\'t this one', () async {
      final intent = await sent();

      payments.receiveMessage(transferText(to: '000400000000999'));

      expect(
        payments.get(intent.id).status,
        PaymentStatus.awaitingConfirmation,
      );
    });

    test('nor is another amount', () async {
      final intent = await sent();

      payments.receiveMessage(alertText(amount: '9,000'));

      expect(
        payments.get(intent.id).status,
        PaymentStatus.awaitingConfirmation,
      );
    });

    test('nor money leaving another account', () async {
      final intent = await sent();

      payments.receiveMessage(alertText(digits: '9999'));

      expect(
        payments.get(intent.id).status,
        PaymentStatus.awaitingConfirmation,
      );
    });

    test('an alert that could be either of two waiting is left to the '
        'person', () async {
      final first = await sent(key: 'one');
      // To someone else: the alert names no one, so it could be either.
      final other = payments.create(
        request(to: '000400000099999'),
        clientKey: 'two',
      );
      await payments.send(other.id);
      final second = payments.returnedFromRail(other.id);

      expect(payments.receiveMessage(alertText()), MessageResult.needsPerson);

      expect(payments.get(first.id).status, PaymentStatus.awaitingConfirmation);
      expect(
        payments.get(second.id).status,
        PaymentStatus.awaitingConfirmation,
      );
    });

    test('with nothing waiting, a BK text is recorded as before', () {
      expect(payments.receiveMessage(alertText()), MessageResult.recorded);
      expect(spent(), 10000);
    });

    test('a card purchase is never read as a transfer', () {
      const rail = BkAppRail(_NeverLaunch());
      expect(
        rail.readMessage(
          'TEST,RWF10 000 Purchase approved with **1234 at TEST SHOP on '
          '16:27 27.11.26.Avail Bal RWF136 757.Queries?Call +250700000000.',
        ),
        isNull,
      );
    });
  });

  group('the Android launcher', () {
    const channel = MethodChannel('tech.corecrest.tunga/bk_app');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final (answer, launch) in [
      ('OPENED', BkAppLaunch.opened),
      ('MISSING', BkAppLaunch.missing),
      ('UNTRUSTED', BkAppLaunch.untrusted),
      ('FAILED', BkAppLaunch.failed),
      ('SOMETHING ELSE', BkAppLaunch.failed),
    ]) {
      test('hands over only the link, and reads $answer', () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'open');
          expect(call.arguments, {'uri': '$payeeLink?amount=5&currency=RWF'});
          return answer;
        });
        expect(
          await const AndroidBkAppLauncher().open(
            BkTransferLink.of(payee, amount: 5)!,
          ),
          launch,
        );
      });
    }

    test('an error from Android is a launch that failed', () async {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: 'invalid_link');
      });
      expect(
        await const AndroidBkAppLauncher().open(BkTransferLink.of(payee)!),
        BkAppLaunch.failed,
      );
    });
  });
}

const String payeeLink = 'bkmobile://pay/transfer/000400000000001';

class _NeverLaunch implements BkAppLauncher {
  const _NeverLaunch();

  @override
  Future<BkAppLaunch> open(BkTransferLink link) =>
      throw StateError('This test must not open BK Mobile');
}
