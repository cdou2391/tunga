import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/places/merchant_places.dart';
import 'package:tunga/places/place_reader.dart';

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

void main() {
  group('a label from address parts', () {
    test('the street, then the area', () {
      expect(
        placeLabel({
          'feature': 'KG 7 Ave',
          'street': 'KG 7 Ave',
          'area': 'Kimihurura',
          'town': 'Kigali',
        }),
        'KG 7 Ave, Kimihurura',
      );
    });

    test('a named place before its street', () {
      expect(
        placeLabel({
          'feature': 'Test Mall',
          'street': 'KN 4 Ave',
          'town': 'Kigali',
        }),
        'Test Mall, Kigali',
      );
    });

    test('plus codes and house numbers are left out', () {
      expect(
        placeLabel({
          'feature': 'XQ2C+4F',
          'street': 'KG 9 St',
          'town': 'Kigali',
        }),
        'KG 9 St, Kigali',
      );
      expect(
        placeLabel({'feature': '12', 'number': '12', 'district': 'Gasabo'}),
        'Gasabo',
      );
    });

    test('the area once, and nothing when nothing is usable', () {
      expect(placeLabel({'feature': 'Kigali', 'town': 'Kigali'}), 'Kigali');
      expect(placeLabel({'feature': 'XQ2C+4F'}), '');
      expect(placeLabel({}), '');
    });
  });

  group('naming places', () {
    late TestDatabase database;
    late Ledger ledger;
    late FakePlaceReader reader;
    var ids = 0;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
      reader = FakePlaceReader();
      ledger.places.setOn(true);
    });

    tearDown(() => database.dispose());

    MerchantPlaces places() => ledger.places;

    /// A place for [code], [northM] metres north of a made-up spot, recorded
    /// on day [day] of November.
    void placeFor(String code, {double northM = 0, int day = 1}) {
      database.db.execute(
        'INSERT INTO merchant_places (id, merchant_code, latitude, longitude, '
        'accuracy_m, recorded_at) VALUES (?, ?, ?, 30.06, 10, ?)',
        [
          'place-${ids++}',
          code,
          -1.95 + northM / 111320,
          DateTime.utc(2026, 11, day).toIso8601String(),
        ],
      );
    }

    String key(double northM) => '${-1.95 + northM / 111320},30.06';

    List<String?> names() => [
      for (final merchant in places().merchants())
        for (final place in merchant.places) place.name,
    ];

    test('nothing is looked up while place names are off', () async {
      placeFor('123456');

      expect(await places().nameMissing(reader), 0);

      expect(reader.lookups, isEmpty);
      expect(places().unnamed, 1);
    });

    test('each place is named once, newest first', () async {
      placeFor('123456', day: 1);
      placeFor('654321', northM: 500, day: 2);
      reader.names = {key(0): 'KG 7 Ave, Kimihurura', key(500): 'Test Mall'};
      places().setNamesOn(true);

      expect(await places().nameMissing(reader), 2);

      expect(reader.lookups.first, (-1.95 + 500 / 111320, 30.06));
      expect(names(), ['Test Mall', 'KG 7 Ave, Kimihurura']);
      expect(places().unnamed, 0);
      expect(await places().nameMissing(reader), 0);
      expect(reader.lookups, hasLength(2));
    });

    test('a place next to a named one takes its name', () async {
      placeFor('123456', day: 1);
      placeFor('654321', northM: 10, day: 2);
      reader.names = {key(10): 'Test Mall'};
      places().setNamesOn(true);

      await places().nameMissing(reader);

      expect(reader.lookups, hasLength(1));
      expect(names(), ['Test Mall', 'Test Mall']);
    });

    test('one with no name found isn\'t asked about again', () async {
      placeFor('123456');
      places().setNamesOn(true);

      expect(await places().nameMissing(reader), 1);
      await places().nameMissing(reader);

      expect(reader.lookups, hasLength(1));
      expect(names(), [null]);
      expect(places().unnamed, 0);
    });

    test('offline, it stops and tries again later', () async {
      placeFor('123456', day: 1);
      placeFor('654321', northM: 500, day: 2);
      reader.offline = true;
      places().setNamesOn(true);

      expect(await places().nameMissing(reader), 0);
      expect(reader.lookups, hasLength(1));
      expect(places().unnamed, 2);

      reader.offline = false;
      reader.names = {key(0): 'Kimihurura'};
      expect(await places().nameMissing(reader), 2);
      expect(names(), [null, 'Kimihurura']);
    });

    test('lookups go a few at a time', () async {
      for (var i = 0; i < MerchantPlaces.namesAtOnce + 5; i++) {
        placeFor('code-$i', northM: i * 1000.0);
      }
      places().setNamesOn(true);

      await places().nameMissing(reader);

      expect(reader.lookups, hasLength(MerchantPlaces.namesAtOnce));
      expect(places().unnamed, 5);
    });

    test('forgetting places takes their names too', () async {
      placeFor('123456');
      reader.names = {key(0): 'Kimihurura'};
      places().setNamesOn(true);
      await places().nameMissing(reader);

      places().forget();

      expect(places().merchants(), isEmpty);
      expect(places().latestFor(['123456']), isNull);
    });

    test('a merchant paid with names on gets its place named', () async {
      final wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 500000,
      );
      reader.place = const Place(
        latitude: -1.95,
        longitude: 30.06,
        accuracyM: 20,
      );
      reader.names = {'-1.95,30.06': 'KG 7 Ave, Kimihurura'};
      places().setNamesOn(true);
      final payments = PaymentOrchestrator(
        database.db,
        ledger,
        RailRegistry([_Rail()]),
        placeReader: reader,
      );
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: wallet,
          destinationKind: DestinationKind.merchantCode,
          destinationIdentifier: '123456',
          amountMinor: 1000,
        ),
        clientKey: 'key-1',
      );
      await payments.send(intent.id);
      await payments.lastPlaceReading;

      payments.reportCompleted(intent.id);
      await pumpEventQueue();

      expect(places().latestFor(['123456'])!.name, 'KG 7 Ave, Kimihurura');
    });
  });
}
