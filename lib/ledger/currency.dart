import 'package:flutter/foundation.dart' show immutable;

/// A currency Ranga can track, and how many decimals its amounts have.
class Currency {
  const Currency(this.code, this.name, this.decimals);

  final String code;
  final String name;
  final int decimals;
}

/// The ISO 4217 currencies Ranga supports, with their decimal places. Adding
/// one here is all a new currency needs.
const List<Currency> supportedCurrencies = [
  Currency('RWF', 'Rwandan franc', 0),
  Currency('USD', 'US dollar', 2),
  Currency('EUR', 'Euro', 2),
  Currency('GBP', 'British pound', 2),
  Currency('KES', 'Kenyan shilling', 2),
];

bool isSupportedCurrency(String code) =>
    supportedCurrencies.any((currency) => currency.code == code);

/// An exact amount of one currency, in its smallest unit. Amounts in different
/// currencies are never added together.
@immutable
class Money {
  const Money(this.minor, this.currency);

  /// Zero in [currency].
  const Money.zero(this.currency) : minor = 0;

  final int minor;
  final String currency;

  bool get isZero => minor == 0;
  bool get isNegative => minor < 0;

  Money operator +(Money other) {
    _sameCurrency(other);
    return Money(minor + other.minor, currency);
  }

  Money operator -(Money other) {
    _sameCurrency(other);
    return Money(minor - other.minor, currency);
  }

  Money operator -() => Money(-minor, currency);

  void _sameCurrency(Money other) {
    if (other.currency != currency) {
      throw ArgumentError(
        "Can't combine $currency and ${other.currency} without a rate.",
      );
    }
  }

  /// Such as `RWF 50,000` or `−USD 12.50`.
  String format() => formatMoney(minor, currency);

  @override
  bool operator ==(Object other) =>
      other is Money && other.minor == minor && other.currency == currency;

  @override
  int get hashCode => Object.hash(minor, currency);

  @override
  String toString() => format();
}

Currency currencyFor(String code) => supportedCurrencies.firstWhere(
  (currency) => currency.code == code,
  orElse: () => Currency(code, code, 2),
);

/// Formats a stored amount for display, such as `RWF 50,000` or `−USD 12.50`.
String formatMoney(int minor, String code) {
  // A real minus sign, as in −RWF 1,500.
  final sign = minor < 0 ? '−' : '';
  return '$sign$code ${formatAmount(minor.abs(), code)}';
}

/// Formats an amount without its currency code, such as `50,000`.
String formatAmount(int minor, String code) {
  final decimals = currencyFor(code).decimals;
  final digits = minor.abs().toString().padLeft(decimals + 1, '0');
  final whole = digits.substring(0, digits.length - decimals);
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => ',',
  );
  final sign = minor < 0 ? '-' : '';
  if (decimals == 0) return '$sign$grouped';
  return '$sign$grouped.${digits.substring(digits.length - decimals)}';
}

/// Reads an amount a person typed into the stored integer, without ever using
/// floating point. Returns null if it isn't a valid amount in this currency.
int? parseAmount(String input, String code, {bool allowNegative = false}) {
  final decimals = currencyFor(code).decimals;
  var text = input.trim().replaceAll(',', '').replaceAll(' ', '');
  var negative = false;
  if (text.startsWith('-')) {
    if (!allowNegative) return null;
    negative = true;
    text = text.substring(1);
  }

  final match = RegExp(r'^(\d*)(?:\.(\d*))?$').firstMatch(text);
  if (match == null) return null;
  final whole = match.group(1) ?? '';
  final fraction = match.group(2) ?? '';
  if (whole.isEmpty && fraction.isEmpty) return null;
  if (fraction.length > decimals) return null;

  final digits = whole + fraction.padRight(decimals, '0');
  // 15 digits stays well inside what the database and arithmetic hold exactly.
  final significant = digits.replaceFirst(RegExp(r'^0+'), '');
  if (significant.length > 15) return null;

  final value = significant.isEmpty ? 0 : int.parse(significant);
  return negative ? -value : value;
}
