import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/fx/consolidated_total.dart';
import 'package:ranga/fx/rate_book.dart';
import 'package:ranga/ledger/currency.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late RateBook rates;
  final monday = DateTime.utc(2026, 11, 2);
  final tuesday = DateTime.utc(2026, 11, 3);

  setUp(() {
    database = TestDatabase();
    rates = RateBook(database.db);
  });

  tearDown(() => database.dispose());

  void publish(DateTime at, Map<String, String> values) =>
      rates.save(provider: 'Test', base: 'USD', effectiveAt: at, rates: values);

  group('the rate book', () {
    test('has nothing until rates are saved', () {
      expect(rates.latestAt, isNull);
      expect(rates.latest('USD', 'RWF'), isNull);
    });

    test('gives a rate as published, and the other way round', () {
      publish(monday, {'RWF': '1450'});

      final there = rates.latest('USD', 'RWF')!;
      expect(there.rate.toDecimalString(), '1450');
      expect(there.provider, 'Test');
      expect(there.effectiveAt, monday);
      expect(
        rates.latest('RWF', 'USD')!.rate.convert(const Money(14500, 'RWF')),
        const Money(1000, 'USD'),
      );
    });

    test(
      'works out a rate through the currency they were published against',
      () {
        publish(monday, {'RWF': '1450', 'KES': '129'});

        final kesRwf = rates.latest('KES', 'RWF')!;
        expect(
          kesRwf.rate.convert(const Money(12900, 'KES')),
          const Money(1450, 'RWF'),
        );
        expect(kesRwf.effectiveAt, monday);
      },
    );

    test('uses the newest rates', () {
      publish(monday, {'RWF': '1450'});
      publish(tuesday, {'RWF': '1460'});

      expect(rates.latest('USD', 'RWF')!.rate.toDecimalString(), '1460');
      expect(rates.latestAt, tuesday);
    });

    test('saving the same rates twice keeps one copy', () {
      publish(monday, {'RWF': '1450'});
      publish(monday, {'RWF': '1450'});

      final count = database.db
          .select('SELECT COUNT(*) AS n FROM exchange_rates')
          .single['n'];
      expect(count, 1);
    });

    test('skips a rate that isn\'t a positive number', () {
      publish(monday, {'RWF': 'oops', 'EUR': '0.92'});

      expect(rates.latest('USD', 'RWF'), isNull);
      expect(rates.latest('USD', 'EUR'), isNotNull);
    });
  });

  group('a total in one currency', () {
    test('needs no rate for amounts already in it', () {
      final total = consolidate({'RWF': 50000}, 'RWF', rates);

      expect(total.total, const Money(50000, 'RWF'));
      expect(total.isComplete, isTrue);
      expect(total.ratesAsOf, isNull);
    });

    test('converts the rest, and says how old the rates are', () {
      publish(monday, {'RWF': '1450'});

      final total = consolidate({'RWF': 50000, 'USD': 10000}, 'RWF', rates);

      expect(total.total, const Money(195000, 'RWF'));
      expect(total.isComplete, isTrue);
      expect(total.ratesAsOf, monday);
    });

    test('leaves out and lists a currency with no rate', () {
      final total = consolidate({'RWF': 50000, 'GBP': 10000}, 'RWF', rates);

      expect(total.total, const Money(50000, 'RWF'));
      expect(total.isComplete, isFalse);
      expect(total.missing, ['GBP']);
    });

    test('changing the currency never changes a balance', () {
      final ledger = Ledger(database.db);
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.mobileWallet,
        openingBalanceMinor: 145000,
      );
      publish(monday, {'RWF': '1450'});

      final inUsd = consolidate(ledger.netWorth(), 'USD', ledger.rates);

      expect(inUsd.total, const Money(10000, 'USD'));
      expect(ledger.account(wallet).balanceMinor, 145000);
      expect(ledger.netWorth(), {'RWF': 145000});
    });
  });
}
