import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/fx/rate_book.dart';
import 'package:ranga/fx/rate_provider.dart';
import 'package:ranga/fx/reporting_currency.dart';
import 'package:ranga/ledger/currency.dart';

import '../support/test_database.dart';

/// Answers like the real provider, or fails like it does offline.
class _FakeProvider implements RateProvider {
  _FakeProvider(this.answer);

  PublishedRates? answer;
  int calls = 0;

  @override
  String get name => 'Fake';

  @override
  Future<PublishedRates> latest() async {
    calls++;
    final rates = answer;
    if (rates == null) throw const SocketException('offline');
    return rates;
  }
}

void main() {
  group('the open provider\'s answer', () {
    const body = '''
      {"result":"success","base_code":"USD","time_last_update_unix":1762473600,
       "rates":{"USD":1,"RWF":1453.27,"EUR":0.9201,"GBP":0.7612,"KES":129.25,
                "JPY":153.1}}
    ''';

    test('keeps the supported currencies, exactly as sent', () {
      final rates = OpenExchangeRateProvider.parse(body);

      expect(rates.base, 'USD');
      expect(rates.effectiveAt, DateTime.utc(2025, 11, 7));
      expect(rates.rates, {
        'RWF': '1453.27',
        'EUR': '0.9201',
        'GBP': '0.7612',
        'KES': '129.25',
      });
    });

    test('that isn\'t a success is refused', () {
      expect(
        () => OpenExchangeRateProvider.parse('{"result":"error"}'),
        throwsFormatException,
      );
    });
  });

  group('refreshing rates', () {
    late TestDatabase database;
    late RateBook rates;
    final now = DateTime.utc(2026, 11, 8, 12);
    final published = PublishedRates(
      base: 'USD',
      effectiveAt: DateTime.utc(2026, 11, 8),
      rates: const {'RWF': '1450'},
    );

    setUp(() {
      database = TestDatabase();
      rates = RateBook(database.db);
    });

    tearDown(() => database.dispose());

    test('fetches and saves when there are none', () async {
      final provider = _FakeProvider(published);
      final refresher = RateRefresher(rates, provider, now: () => now);

      expect(await refresher.refreshIfStale(), isTrue);
      expect(rates.latest('USD', 'RWF')!.provider, 'Fake');
      expect(refresher.updated.value, 1);
    });

    test('doesn\'t fetch while the cached ones are recent', () async {
      final provider = _FakeProvider(published);
      final refresher = RateRefresher(rates, provider, now: () => now);
      await refresher.refreshIfStale();

      expect(await refresher.refreshIfStale(), isFalse);
      expect(provider.calls, 1);
    });

    test('offline, keeps the cached rates and their age', () async {
      rates.save(
        provider: 'Earlier',
        base: 'USD',
        effectiveAt: DateTime.utc(2026, 11, 1),
        rates: const {'RWF': '1440'},
      );
      final refresher = RateRefresher(
        rates,
        _FakeProvider(null),
        now: () => now,
      );

      expect(await refresher.refreshIfStale(), isFalse);
      final cached = rates.latest('USD', 'RWF')!;
      expect(cached.rate.toDecimalString(), '1440');
      expect(cached.effectiveAt, DateTime.utc(2026, 11, 1));
    });
  });

  group('the reporting currency', () {
    test('starts as RWF', () {
      expect(ReportingCurrency().code, 'RWF');
    });

    test('remembers a supported choice', () async {
      final store = MemoryReportingCurrencyStore();
      await ReportingCurrency(store: store).set('USD');

      final again = ReportingCurrency(store: store);
      await again.load();
      expect(again.code, 'USD');
    });

    test('ignores a currency it doesn\'t support', () async {
      final reporting = ReportingCurrency();
      await reporting.set('XYZ');
      expect(reporting.code, 'RWF');
      expect(isSupportedCurrency('XYZ'), isFalse);
    });
  });
}
