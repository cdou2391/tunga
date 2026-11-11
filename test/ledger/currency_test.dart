import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/ledger/currency.dart';

void main() {
  group('formatMoney', () {
    test('groups thousands in francs, with no decimals', () {
      expect(formatMoney(0, 'RWF'), 'RWF 0');
      expect(formatMoney(999, 'RWF'), 'RWF 999');
      expect(formatMoney(1000, 'RWF'), 'RWF 1,000');
      expect(formatMoney(1234567, 'RWF'), 'RWF 1,234,567');
    });

    test('shows two decimals for dollars', () {
      expect(formatMoney(5, 'USD'), 'USD 0.05');
      expect(formatMoney(1250, 'USD'), 'USD 12.50');
      expect(formatMoney(123456789, 'USD'), 'USD 1,234,567.89');
    });

    test('puts the sign before the currency', () {
      expect(formatMoney(-50000, 'RWF'), '−RWF 50,000');
      expect(formatMoney(-1250, 'USD'), '−USD 12.50');
    });
  });

  group('parseAmount', () {
    test('reads francs as whole numbers', () {
      expect(parseAmount('50000', 'RWF'), 50000);
      expect(parseAmount(' 50,000 ', 'RWF'), 50000);
      expect(parseAmount('0', 'RWF'), 0);
    });

    test('reads decimals exactly, with no rounding', () {
      expect(parseAmount('12.50', 'USD'), 1250);
      expect(parseAmount('12.5', 'USD'), 1250);
      expect(parseAmount('.5', 'USD'), 50);
      expect(parseAmount('12', 'USD'), 1200);
      expect(parseAmount('0.07', 'USD'), 7);
      expect(parseAmount('1.10', 'USD'), 110);
      expect(parseAmount('4.35', 'USD'), 435);
    });

    test('rejects more decimals than the currency has', () {
      expect(parseAmount('10.5', 'RWF'), isNull);
      expect(parseAmount('1.234', 'USD'), isNull);
    });

    test('rejects text that isn\'t an amount', () {
      for (final input in ['', ' ', '.', '-', 'abc', '1.2.3', '1e5', '--1']) {
        expect(parseAmount(input, 'USD', allowNegative: true), isNull);
      }
    });

    test('only accepts negatives when allowed', () {
      expect(parseAmount('-500', 'RWF'), isNull);
      expect(parseAmount('-500', 'RWF', allowNegative: true), -500);
      expect(parseAmount('-1.50', 'USD', allowNegative: true), -150);
    });

    test('rejects amounts too large to hold exactly', () {
      expect(parseAmount('999999999999999', 'RWF'), 999999999999999);
      expect(parseAmount('1000000000000000', 'RWF'), isNull);
    });

    test('what it formats, it can read back', () {
      for (final minor in [0, 7, 1250, 123456789, -5000]) {
        expect(
          parseAmount(formatAmount(minor, 'USD'), 'USD', allowNegative: true),
          minor,
        );
      }
    });
  });
}
