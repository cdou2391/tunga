import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/payments/payment_status.dart';
import 'package:ranga/places/merchant_places.dart';
import 'package:ranga/places/place_reader.dart';

import '../support/fake_place_reader.dart';
import '../support/test_database.dart';

/// Starts a payment and can't say how it ended, as USSD does.
class _Rail extends PaymentRail {
  @override
  String get id => 'test';

  @override
  RailEligibility check(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => const RailEligibility.yes();

  @override
  Future<SendResult> send(
    PaymentIntent intent, {
    required int attemptNumber,
  }) async => const SendResult(SendOutcome.started);
}

/// A made-up spot, and points a given number of metres north of it.
const double _latitude = -1.95;
const double _longitude = 30.06;
Place _at({double northM = 0, double eastM = 0, double accuracyM = 20}) =>
    Place(
      latitude: _latitude + northM / 111320,
      longitude: _longitude + eastM / 111320,
      accuracyM: accuracyM,
    );

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late FakePlaceReader reader;
  late PaymentOrchestrator payments;
  var keys = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 500000,
    );
    reader = FakePlaceReader(place: _at());
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([_Rail()]),
      placeReader: reader,
    );
  });

  tearDown(() => database.dispose());

  MerchantPlaces places() => ledger.places;

  /// A merchant payment, sent, with its place reading finished.
  Future<PaymentIntent> pay(
    String code, {
    DestinationKind kind = DestinationKind.merchantCode,
  }) async {
    final intent = payments.create(
      PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: kind,
        destinationIdentifier: code,
        amountMinor: 1000,
      ),
      clientKey: 'key-${keys++}',
    );
    await payments.send(intent.id);
    await payments.lastPlaceReading;
    return intent;
  }

  List<String> codes() => [
    for (final row in database.db.select(
      'SELECT merchant_code FROM merchant_places ORDER BY recorded_at, id',
    ))
      row['merchant_code'] as String,
  ];

  group('recording', () {
    setUp(() => places().setOn(true));

    test(
      'a merchant payment that went through keeps where it was paid',
      () async {
        final paid = await pay('123456');
        expect(codes(), isEmpty);

        payments.reportCompleted(paid.id);

        expect(codes(), ['123456']);
        expect(places().near(_at()).single.code, '123456');
      },
    );

    test('one that failed or was cancelled keeps nothing', () async {
      final failed = await pay('123456');
      final cancelled = await pay('654321');

      payments.reportFailed(failed.id);
      payments.reportCancelled(cancelled.id);

      expect(codes(), isEmpty);
    });

    test('one later found to have gone through is kept then', () async {
      final paid = await pay('123456');
      payments.reportFailed(paid.id);

      payments.reportCompleted(paid.id);

      expect(codes(), ['123456']);
    });

    test('a reading that arrives after it went through is kept', () async {
      final late = Completer<Place?>();
      reader.next = late;
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.merchantCode,
          destinationIdentifier: '123456',
          amountMinor: 1000,
        ),
        clientKey: 'late',
      );
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      expect(codes(), isEmpty);

      late.complete(_at());
      await payments.lastPlaceReading;

      expect(codes(), ['123456']);
    });

    test('a payment that was reversed leaves no place', () async {
      final paid = await pay('123456');
      payments.reportCompleted(paid.id);

      payments.reverse(paid.id);

      expect(codes(), isEmpty);
    });

    test('a reading too rough, or none, keeps nothing', () async {
      reader.place = _at(accuracyM: 150);
      payments.reportCompleted((await pay('123456')).id);
      reader.place = null;
      payments.reportCompleted((await pay('654321')).id);

      expect(codes(), isEmpty);
    });

    test('a reading that fails changes nothing about the payment', () async {
      reader.error = Exception('location off');
      final paid = await pay('123456');

      expect(
        payments.reportCompleted(paid.id).status,
        PaymentStatus.userReportedCompleted,
      );
      expect(codes(), isEmpty);
    });

    test('paying a phone number reads nothing', () async {
      payments.reportCompleted(
        (await pay('250788123456', kind: DestinationKind.phone)).id,
      );

      expect(reader.reads, 0);
      expect(codes(), isEmpty);
    });

    test('only the last 10 places of a merchant are kept', () async {
      for (var i = 0; i < 12; i++) {
        reader.place = _at(northM: i.toDouble());
        payments.reportCompleted((await pay('123456')).id);
      }

      expect(places().count, MerchantPlaces.perMerchant);
    });

    test('forget deletes every place', () async {
      payments.reportCompleted((await pay('123456')).id);
      await pay('654321');

      places().forget();
      expect(places().count, 0);
      payments.reportCompleted(
        database.db.select('SELECT id FROM payment_intents').last['id']
            as String,
      );

      expect(places().count, 0);
    });
  });

  test('with places off, nothing is read', () async {
    payments.reportCompleted((await pay('123456')).id);

    expect(reader.reads, 0);
    expect(places().count, 0);
  });

  group('nearby', () {
    setUp(() => places().setOn(true));

    Future<void> paidAt(String code, Place place, {int times = 1}) async {
      reader.place = place;
      for (var i = 0; i < times; i++) {
        payments.reportCompleted((await pay(code)).id);
      }
    }

    test('nearest first, then the most paid, up to three', () async {
      await paidAt('111', _at(northM: 60));
      await paidAt('222', _at(northM: 5));
      await paidAt('333', _at(eastM: 3), times: 3);
      await paidAt('444', _at(northM: 40));

      final near = places().near(_at());

      expect(near.map((merchant) => merchant.code), ['333', '222', '444']);
      expect(near.first.payments, 3);
    });

    test('a merchant beyond reach isn\'t suggested', () async {
      await paidAt('111', _at(northM: 200));

      expect(places().near(_at()), isEmpty);
    });

    test('a rough reading here reaches further, but not too rough', () async {
      await paidAt('111', _at(northM: 130));

      expect(places().near(_at(accuracyM: 20)), isEmpty);
      expect(places().near(_at(accuracyM: 80)).single.code, '111');
      expect(places().near(_at(accuracyM: 150)), isEmpty);
    });

    test('a saved merchant shows by its name', () async {
      ledger.beneficiaries.add(
        name: 'Corner Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '111',
      );
      await paidAt('111', _at());

      expect(places().near(_at()).single.name, 'Corner Shop');
    });
  });

  group('the list', () {
    setUp(() => places().setOn(true));

    test('each merchant with its places, the latest paid first', () async {
      reader.place = _at(northM: 1, accuracyM: 12);
      payments.reportCompleted((await pay('111')).id);
      reader.place = _at(northM: 2);
      payments.reportCompleted((await pay('222')).id);
      reader.place = _at(northM: 3, accuracyM: 30);
      payments.reportCompleted((await pay('111')).id);

      final merchants = places().merchants();

      expect(merchants.map((merchant) => merchant.code), ['111', '222']);
      expect(merchants.first.places, hasLength(2));
      expect(merchants.first.places.first.accuracyM, 30);
      expect(merchants.first.places.last.accuracyM, 12);
    });

    test('a saved merchant has its name', () async {
      ledger.beneficiaries.add(
        name: 'Corner Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '111',
      );
      payments.reportCompleted((await pay('111')).id);

      expect(places().merchants().single.name, 'Corner Shop');
    });

    test('one merchant can be forgotten, and others stay', () async {
      payments.reportCompleted((await pay('111')).id);
      payments.reportCompleted((await pay('222')).id);
      final waiting = await pay('111');

      places().forgetMerchant('111');
      payments.reportCompleted(waiting.id);

      expect(places().merchants().single.code, '222');
    });
  });

  group('the offer', () {
    test('is made on the first merchant payment', () {
      expect(places().shouldOffer, isTrue);
    });

    test(
      'after Not now, waits five merchant payments, then asks once more',
      () async {
        places().declineOffer();
        for (var i = 0; i < 4; i++) {
          await pay('$i');
        }
        expect(places().shouldOffer, isFalse);
        await pay('5');
        expect(places().shouldOffer, isTrue);

        places().declineOffer();
        for (var i = 0; i < 10; i++) {
          await pay('x$i');
        }
        expect(places().shouldOffer, isFalse);
      },
    );

    test('turning places on answers it', () {
      places().setOn(true);
      places().setOn(false);

      expect(places().shouldOffer, isFalse);
    });
  });

  test('distances are in metres', () {
    expect(
      MerchantPlaces.distanceM(
        _latitude,
        _longitude,
        _latitude + 0.001,
        _longitude,
      ),
      closeTo(111.2, 0.5),
    );
  });
}
