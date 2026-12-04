import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/places/merchant_places_screen.dart';
import 'package:tunga/places/place_reader.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';
import '../support/fake_place_reader.dart';
import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

const Place _here = Place(latitude: -1.95, longitude: 30.06, accuracyM: 15);

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late FakePlaceReader reader;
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
    reader = FakePlaceReader(place: _here);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer())]),
      placeReader: reader,
    );
  });

  tearDown(() => database.dispose());

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTungaTheme(), home: screen),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
  }

  Future<void> openPay(WidgetTester tester) async {
    await pump(tester, SendMoneyScreen(ledger: ledger, payments: payments));
    await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));
  }

  /// Types a merchant code and amount, and goes on to review.
  Future<void> review(WidgetTester tester, {String code = '000123'}) async {
    await press(tester, code);
    await tap(tester, find.byKey(const ValueKey('keypad-next')));
    await press(tester, '500');
    await tap(tester, find.byKey(const ValueKey('keypad-next')));
  }

  /// A merchant paid here before.
  void paidHere(String code) {
    ledger.places.setOn(true);
    final intent = payments.create(
      PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.merchantCode,
        destinationIdentifier: code,
        amountMinor: 1000,
      ),
      clientKey: 'before-$code',
    );
    ledger.places.hold(intent.id, _here);
    database.db.execute(
      "UPDATE payment_intents SET status = 'SUBMITTED' WHERE id = ?",
      [intent.id],
    );
    payments.reportCompleted(intent.id);
  }

  group('the offer', () {
    testWidgets('comes before the first merchant payment, and turns it on', (
      tester,
    ) async {
      await openPay(tester);
      await review(tester);

      await tap(tester, find.text('Confirm & continue'));
      expect(find.text('Remember where you pay merchants?'), findsOneWidget);
      await tap(tester, find.text('Turn on'));
      await payments.lastPlaceReading;

      expect(reader.asks, 1);
      expect(ledger.places.isOn, isTrue);
      expect(reader.reads, 1);
      // The payment went ahead.
      expect(find.text('Yes, it went through'), findsOneWidget);
    });

    testWidgets('Not now pays without places', (tester) async {
      await openPay(tester);
      await review(tester);

      await tap(tester, find.text('Confirm & continue'));
      await tap(tester, find.text('Not now'));

      expect(reader.asks, 0);
      expect(reader.reads, 0);
      expect(ledger.places.isOn, isFalse);
      expect(ledger.places.shouldOffer, isFalse);
      expect(find.text('Yes, it went through'), findsOneWidget);
    });

    testWidgets('only approximate location leaves it off, and asked', (
      tester,
    ) async {
      reader.granted = PlaceAccess.approximate;
      await openPay(tester);
      await review(tester);

      await tap(tester, find.text('Confirm & continue'));
      await tap(tester, find.text('Turn on'));

      expect(ledger.places.isOn, isFalse);
      expect(ledger.places.shouldOffer, isFalse);
      expect(find.text('Yes, it went through'), findsOneWidget);
    });

    testWidgets('isn\'t made for sending money', (tester) async {
      await pump(tester, SendMoneyScreen(ledger: ledger, payments: payments));
      await press(tester, '0788123456');
      await press(tester, '500');
      await tap(tester, find.byKey(const ValueKey('keypad-next')));

      await tap(tester, find.text('Confirm & continue'));

      expect(find.text('Remember where you pay merchants?'), findsNothing);
    });
  });

  group('nearby on Pay', () {
    testWidgets('a merchant paid here is offered, and fills in its code', (
      tester,
    ) async {
      paidHere('000123');
      await openPay(tester);

      expect(find.byKey(const ValueKey('nearby-000123')), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('nearby-000123')));

      expect(find.text('000123'), findsOneWidget);
      // The amount is typed as usual.
      await press(tester, '500');
      expect(find.text('500'), findsOneWidget);
      expect(find.byKey(const ValueKey('nearby-000123')), findsNothing);
    });

    testWidgets('a saved merchant shows by name and is chosen', (tester) async {
      ledger.beneficiaries.add(
        name: 'Corner Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '000123',
      );
      paidHere('000123');
      await openPay(tester);

      await tap(tester, find.text('Corner Shop'));

      expect(find.text('Change'), findsOneWidget);
    });

    testWidgets('nothing is offered somewhere else', (tester) async {
      paidHere('000123');
      reader.place = const Place(
        latitude: -1.96,
        longitude: 30.06,
        accuracyM: 15,
      );
      await openPay(tester);

      expect(find.byKey(const ValueKey('nearby-000123')), findsNothing);
    });

    testWidgets('a rough reading doesn\'t stop it looking again', (
      tester,
    ) async {
      paidHere('000123');
      // Indoors, at first only the mobile network's rough guess.
      reader.place = const Place(
        latitude: -1.95,
        longitude: 30.06,
        accuracyM: 900,
      );
      await openPay(tester);
      expect(find.byKey(const ValueKey('nearby-000123')), findsNothing);

      reader.place = _here;
      await tap(tester, find.byKey(const ValueKey('payment-type-Send money')));
      await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));

      expect(find.byKey(const ValueKey('nearby-000123')), findsOneWidget);
    });

    testWidgets('coming back to Pay looks again', (tester) async {
      paidHere('000123');
      reader.place = null;
      await openPay(tester);
      expect(find.byKey(const ValueKey('nearby-000123')), findsNothing);

      reader.place = _here;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: SendMoneyScreen(
            ledger: ledger,
            payments: payments,
            shownCount: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('nearby-000123')), findsOneWidget);
    });

    testWidgets('with places off, nothing is read', (tester) async {
      paidHere('000123');
      ledger.places.setOn(false);
      final before = reader.reads;
      await openPay(tester);

      expect(reader.reads, before);
      expect(find.byKey(const ValueKey('nearby-000123')), findsNothing);
    });

    testWidgets('sending money reads nothing', (tester) async {
      paidHere('000123');
      final before = reader.reads;
      await pump(tester, SendMoneyScreen(ledger: ledger, payments: payments));

      expect(reader.reads, before);
    });
  });

  group('Settings', () {
    /// Saved places now live in More; open the same screen from here.
    Future<void> openSavedPlaces(WidgetTester tester) async {
      Navigator.of(tester.element(find.byType(ProfileScreen))).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              MerchantPlacesScreen(places: ledger.places, reader: reader),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pumpProfile(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: ProfileScreen(
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            messages: FakeMessageSource(),
            places: ledger.places,
            placeReader: reader,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('turning it on asks for location', (tester) async {
      await pumpProfile(tester);
      expect(find.text('Suggest merchants on Pay'), findsOneWidget);

      await tap(tester, find.text('Remember places'));

      expect(reader.asks, 1);
      expect(ledger.places.isOn, isTrue);
    });

    testWidgets('denied in settings says how to allow it', (tester) async {
      reader.granted = PlaceAccess.blocked;
      await pumpProfile(tester);

      await tap(tester, find.text('Remember places'));

      expect(ledger.places.isOn, isFalse);
      expect(
        find.text("Allow location for tunga in your phone's settings."),
        findsOneWidget,
      );
    });

    testWidgets('on without precise location says so', (tester) async {
      ledger.places.setOn(true);
      reader.current = PlaceAccess.approximate;
      await pumpProfile(tester);

      expect(find.text('Needs precise location'), findsOneWidget);
    });

    testWidgets('places can be forgotten', (tester) async {
      paidHere('000123');
      reader.current = PlaceAccess.precise;
      await pumpProfile(tester);
      expect(find.text('1 place saved'), findsOneWidget);

      await tap(tester, find.text('Forget all places'));
      await tap(tester, find.text('Forget'));

      expect(ledger.places.count, 0);
      expect(find.text('Forget all places'), findsNothing);
      // Still on: new places are saved from the next payment.
      expect(ledger.places.isOn, isTrue);
    });

    testWidgets('saved places list each merchant and where it was paid', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      paidHere('000123');
      await pumpProfile(tester);

      await openSavedPlaces(tester);
      expect(find.text('Merchant places'), findsOneWidget);
      expect(find.text('000123'), findsOneWidget);

      await tap(tester, find.text('000123'));
      expect(find.text('-1.95000, 30.06000'), findsOneWidget);
      expect(find.textContaining('±15 m'), findsOneWidget);
      await tap(tester, find.byTooltip('Copy'));
      expect(copied, '-1.95000, 30.06000');
      expect(find.text('Copied.'), findsOneWidget);
    });

    testWidgets('place names are asked for, then shown', (tester) async {
      paidHere('000123');
      reader.current = PlaceAccess.precise;
      reader.names = {'-1.95,30.06': 'KG 7 Ave, Kimihurura'};
      await pumpProfile(tester);
      expect(find.text('Show street and area names'), findsOneWidget);

      await tap(tester, find.text('Place names'));
      expect(find.text('Look up place names?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(ledger.places.namesOn, isFalse);
      expect(reader.lookups, isEmpty);

      await tap(tester, find.text('Place names'));
      await tap(tester, find.text('Turn on'));
      expect(ledger.places.namesOn, isTrue);
      expect(find.text("From your phone's map service"), findsOneWidget);

      await openSavedPlaces(tester);
      expect(find.textContaining('KG 7 Ave, Kimihurura'), findsOneWidget);
      await tap(tester, find.text('000123'));
      expect(find.text('KG 7 Ave, Kimihurura'), findsOneWidget);
      expect(find.textContaining('-1.95000, 30.06000'), findsOneWidget);
    });

    testWidgets('offline, place names say they wait', (tester) async {
      paidHere('000123');
      reader.offline = true;
      await pumpProfile(tester);

      await tap(tester, find.text('Place names'));
      await tap(tester, find.text('Turn on'));

      expect(ledger.places.namesOn, isTrue);
      expect(
        find.text("Couldn't name every place now. tunga tries again later."),
        findsOneWidget,
      );
    });

    testWidgets('without a map service, place names can\'t be turned on', (
      tester,
    ) async {
      ledger.places.setOn(true);
      reader.namer = false;
      await pumpProfile(tester);

      expect(find.text('Not available on this phone'), findsOneWidget);
      await tap(tester, find.text('Place names'));
      expect(find.text('Look up place names?'), findsNothing);
    });

    testWidgets('place names fit a narrow phone at large text', (tester) async {
      paidHere('000123');
      ledger.places.setNamesOn(true);
      database.db.execute(
        "UPDATE merchant_places SET place_name = 'KG 7 Ave, Kimihurura'",
      );
      tester.view.physicalSize = const Size(320, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: ProfileScreen(
              appLock: unlockedAppLock(),
              appTheme: AppTheme(store: FakeAppThemeStore()),
              messages: FakeMessageSource(),
              places: ledger.places,
              placeReader: reader,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await openSavedPlaces(tester);
      await tester.tap(find.text('000123'));
      await tester.pumpAndSettle();
      expect(find.text('KG 7 Ave, Kimihurura'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('place names wait until places are on', (tester) async {
      await pumpProfile(tester);

      expect(find.text('Place names'), findsNothing);
    });

    testWidgets('a merchant can be forgotten from the list', (tester) async {
      paidHere('000123');
      paidHere('000456');
      await pumpProfile(tester);
      await openSavedPlaces(tester);

      await tap(tester, find.text('000123'));
      await tap(tester, find.text('Forget this merchant'));
      expect(find.text('Forget 000123?'), findsOneWidget);
      await tap(tester, find.text('Forget'));

      expect(find.byKey(const ValueKey('merchant-000123')), findsNothing);
      expect(find.byKey(const ValueKey('merchant-000456')), findsOneWidget);

      await tap(tester, find.text('000456'));
      await tap(tester, find.text('Forget this merchant'));
      await tap(tester, find.text('Forget'));
      expect(find.textContaining('No places yet.'), findsOneWidget);

      expect(ledger.places.count, 0);
    });
  });
}
