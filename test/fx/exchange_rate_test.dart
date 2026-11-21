import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/fx/exchange_rate.dart';
import 'package:ranga/ledger/currency.dart';

void main() {
  group('currencies', () {
    test('have their own decimals', () {
      expect(currencyFor('RWF').decimals, 0);
      for (final code in ['USD', 'EUR', 'GBP', 'KES']) {
        expect(currencyFor(code).decimals, 2, reason: code);
        expect(isSupportedCurrency(code), isTrue, reason: code);
      }
    });

    test('format in their own precision', () {
      expect(formatMoney(150000, 'RWF'), 'RWF 150,000');
      expect(formatMoney(1250, 'USD'), 'USD 12.50');
      expect(formatMoney(-99, 'GBP'), '−GBP 0.99');
      expect(formatMoney(123456789, 'KES'), 'KES 1,234,567.89');
    });

    test('refuse more decimals than a currency has', () {
      expect(parseAmount('12.5', 'RWF'), isNull);
      expect(parseAmount('12.505', 'USD'), isNull);
      expect(parseAmount('12.5', 'USD'), 1250);
      expect(parseAmount('1,500', 'KES'), 150000);
    });
  });

  group('money', () {
    test('adds and subtracts in one currency', () {
      expect(
        const Money(1000, 'USD') + const Money(250, 'USD'),
        const Money(1250, 'USD'),
      );
      expect(
        const Money(1000, 'USD') - const Money(250, 'USD'),
        const Money(750, 'USD'),
      );
      expect(-const Money(5, 'RWF'), const Money(-5, 'RWF'));
    });

    test('never adds two currencies without a rate', () {
      expect(
        () => const Money(1, 'USD') + const Money(1, 'RWF'),
        throwsArgumentError,
      );
    });
  });

  group('a rate', () {
    final usdRwf = ExchangeRate.tryParse('USD', 'RWF', '1453.27')!;

    test('is exact, from its decimal text', () {
      expect(usdRwf.toDecimalString(), '1453.27');
      expect(
        ExchangeRate.tryParse('USD', 'EUR', '0.9201')!.toDecimalString(),
        '0.9201',
      );
    });

    test('refuses text that isn\'t a positive number', () {
      for (final text in ['', 'abc', '0', '-1', '1e5', '1.2.3']) {
        expect(ExchangeRate.tryParse('USD', 'RWF', text), isNull, reason: text);
      }
    });

    test('converts between precisions, in whole units', () {
      // USD 12.50 at 1,453.27 is RWF 18,165.875, which rounds up.
      expect(
        usdRwf.convert(const Money(1250, 'USD')),
        const Money(18166, 'RWF'),
      );
      // RWF 10,000 back is USD 6.881..., which rounds to 6.88.
      expect(
        usdRwf.inverse.convert(const Money(10000, 'RWF')),
        const Money(688, 'USD'),
      );
    });

    test('rounds halves away from zero, every time', () {
      final half = ExchangeRate.tryParse('USD', 'RWF', '100.5')!;
      // USD 0.01 is RWF 1.005 → 1; USD 0.03 is RWF 3.015 → 3; a half goes up.
      expect(half.convert(const Money(1, 'USD')), const Money(1, 'RWF'));
      final even = ExchangeRate.tryParse('USD', 'RWF', '150')!;
      expect(even.convert(const Money(1, 'USD')), const Money(2, 'RWF'));
      expect(even.convert(const Money(-1, 'USD')), const Money(-2, 'RWF'));
    });

    test('can come from the amounts that actually moved', () {
      final rate = ExchangeRate.fromAmounts(
        const Money(2000, 'USD'),
        const Money(29000, 'RWF'),
      );
      expect(rate.toDecimalString(), '1450');
      expect(rate.describe(), '1 USD = 1,450 RWF');
    });

    test('keeps a rate that doesn\'t end to ten places', () {
      final third = ExchangeRate.fromAmounts(
        const Money(300, 'USD'),
        const Money(100, 'EUR'),
      );
      expect(third.toDecimalString(), '0.3333333333');
    });

    test('chains through a shared currency', () {
      final usdKes = ExchangeRate.tryParse('USD', 'KES', '129.25')!;
      final kesRwf = usdKes.inverse.then(usdRwf);
      expect(
        kesRwf.convert(const Money(100000, 'KES')),
        const Money(11244, 'RWF'),
      );
    });

    test('only converts its own base currency', () {
      expect(() => usdRwf.convert(const Money(1, 'EUR')), throwsArgumentError);
    });

    test(
      'scaled conversions round once after the monthly fraction and FX rate',
      () {
        final rate = ExchangeRate.tryParse('USD', 'RWF', '1400')!;
        expect(
          rate.convertScaled(
            const Money(1, 'USD'),
            numerator: 1,
            denominator: 12,
          ),
          const Money(1, 'RWF'),
        );
        expect(
          rate.inverse.convertScaled(
            const Money(2, 'RWF'),
            numerator: 52,
            denominator: 12,
          ),
          const Money(1, 'USD'),
        );
        expect(
          rate.inverse.convert(const Money(2, 'RWF')),
          const Money(0, 'USD'),
        );
      },
    );

    test('scaled conversions retain half-away-from-zero rounding', () {
      final rate = ExchangeRate.tryParse('USD', 'RWF', '150')!;
      expect(
        rate.convertScaled(const Money(1, 'USD'), numerator: 1, denominator: 3),
        const Money(1, 'RWF'),
      );
      expect(
        rate.convertScaled(
          const Money(-1, 'USD'),
          numerator: 1,
          denominator: 3,
        ),
        const Money(-1, 'RWF'),
      );
    });

    test(
      'scaled conversions require positive factors and the right currency',
      () {
        for (final (numerator, denominator) in [
          (0, 1),
          (-1, 1),
          (1, 0),
          (1, -1),
        ]) {
          expect(
            () => usdRwf.convertScaled(
              const Money(1, 'USD'),
              numerator: numerator,
              denominator: denominator,
            ),
            throwsArgumentError,
          );
        }
        expect(
          () => usdRwf.convertScaled(
            const Money(1, 'EUR'),
            numerator: 1,
            denominator: 12,
          ),
          throwsArgumentError,
        );
      },
    );
  });
}
