import 'package:flutter/foundation.dart' show immutable;

import '../ledger/currency.dart';

/// How many decimal places a rate keeps when it's stored or shown. Amounts are
/// what a conversion records; a rate worked out from them is only rounded here.
const int rateDecimals = 10;

/// An exchange rate, held as an exact fraction: how many units of [quote] one
/// unit of [base] buys. No floating point is ever used, so a rate typed as
/// `1453.27` stays exactly that.
@immutable
class ExchangeRate {
  ExchangeRate._(this.base, this.quote, BigInt numerator, BigInt denominator)
    : assert(denominator > BigInt.zero),
      _numerator = numerator ~/ numerator.gcd(denominator),
      _denominator = denominator ~/ numerator.gcd(denominator);

  /// A rate from its decimal text, such as `1453.27`. Returns null if the text
  /// isn't a positive decimal number.
  static ExchangeRate? tryParse(String base, String quote, String text) {
    final match = RegExp(r'^\s*(\d*)(?:\.(\d*))?\s*$').firstMatch(text);
    if (match == null) return null;
    final whole = match.group(1) ?? '';
    final fraction = match.group(2) ?? '';
    if (whole.isEmpty && fraction.isEmpty) return null;
    final numerator = BigInt.parse('${whole.isEmpty ? '0' : whole}$fraction');
    if (numerator == BigInt.zero) return null;
    return ExchangeRate._(
      base,
      quote,
      numerator,
      BigInt.from(10).pow(fraction.length),
    );
  }

  /// The rate a conversion actually used: [settled] for [original].
  factory ExchangeRate.fromAmounts(Money original, Money settled) {
    if (original.minor <= 0 || settled.minor <= 0) {
      throw ArgumentError('A rate needs two positive amounts.');
    }
    // Per whole unit, so the scales of the two currencies cancel out.
    final originalScale = BigInt.from(10).pow(_decimals(original.currency));
    final settledScale = BigInt.from(10).pow(_decimals(settled.currency));
    return ExchangeRate._(
      original.currency,
      settled.currency,
      BigInt.from(settled.minor) * originalScale,
      BigInt.from(original.minor) * settledScale,
    );
  }

  final String base;
  final String quote;
  final BigInt _numerator;
  final BigInt _denominator;

  /// Whether one [base] buys less than one [quote], such as RWF in USD.
  bool get isBelowOne => _numerator < _denominator;

  /// The rate the way round people quote it: at least 1, so `1 USD = 1,450
  /// RWF` rather than `1 RWF = 0.0007 USD`.
  ExchangeRate get readable => isBelowOne ? inverse : this;

  /// The same rate the other way round.
  ExchangeRate get inverse =>
      ExchangeRate._(quote, base, _denominator, _numerator);

  /// This rate followed by [next], whose base must be this rate's quote.
  ExchangeRate then(ExchangeRate next) {
    if (next.base != quote) {
      throw ArgumentError('Can\'t chain $base/$quote with ${next.base}.');
    }
    return ExchangeRate._(
      base,
      next.quote,
      _numerator * next._numerator,
      _denominator * next._denominator,
    );
  }

  /// [amount], which must be in [base], in [quote]. The result is rounded to
  /// the nearest smallest unit, with halves rounded away from zero, so the same
  /// conversion always gives the same amount.
  Money convert(Money amount) {
    if (amount.currency != base) {
      throw ArgumentError('This rate converts $base, not ${amount.currency}.');
    }
    final fromScale = BigInt.from(10).pow(_decimals(base));
    final toScale = BigInt.from(10).pow(_decimals(quote));
    final numerator = BigInt.from(amount.minor) * _numerator * toScale;
    final denominator = _denominator * fromScale;
    return Money(_roundHalfAwayFromZero(numerator, denominator), quote);
  }

  /// Converts [amount] multiplied by a positive fraction, rounding only the
  /// final result. For example, 52/12 turns a weekly cost into a monthly one
  /// without first rounding away small source or converted amounts.
  Money convertScaled(
    Money amount, {
    required int numerator,
    required int denominator,
  }) {
    if (numerator <= 0 || denominator <= 0) {
      throw ArgumentError('A conversion factor must be positive.');
    }
    return ExchangeRate._(
      base,
      quote,
      _numerator * BigInt.from(numerator),
      _denominator * BigInt.from(denominator),
    ).convert(amount);
  }

  /// The rate as decimal text with at most [rateDecimals] places, such as
  /// `1453.27`. A rate that doesn't end, such as a third, is rounded.
  String toDecimalString({int places = rateDecimals}) {
    final scale = BigInt.from(10).pow(places);
    final scaled = _roundHalfAwayFromZero(_numerator * scale, _denominator);
    final digits = scaled.toString().padLeft(places + 1, '0');
    final whole = digits.substring(0, digits.length - places);
    final fraction = digits
        .substring(digits.length - places)
        .replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? whole : '$whole.$fraction';
  }

  /// How a person reads it, such as `1 USD = 1,453.27 RWF`.
  String describe({int places = 4}) {
    final text = toDecimalString(places: places);
    final parts = text.split('.');
    final grouped = parts.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => ',',
    );
    final shown = parts.length == 2 ? '$grouped.${parts[1]}' : grouped;
    return '1 $base = $shown $quote';
  }

  @override
  bool operator ==(Object other) =>
      other is ExchangeRate &&
      other.base == base &&
      other.quote == quote &&
      other._numerator == _numerator &&
      other._denominator == _denominator;

  @override
  int get hashCode => Object.hash(base, quote, _numerator, _denominator);

  @override
  String toString() => '$base/$quote ${toDecimalString()}';
}

int _decimals(String currency) => currencyFor(currency).decimals;

int _roundHalfAwayFromZero(BigInt numerator, BigInt denominator) {
  final negative = numerator.isNegative != denominator.isNegative;
  final n = numerator.abs();
  final d = denominator.abs();
  var quotient = n ~/ d;
  if ((n.remainder(d)) * BigInt.two >= d) quotient += BigInt.one;
  return (negative ? -quotient : quotient).toInt();
}

/// Where a conversion's rate came from.
enum RateKind {
  /// Worked out from the amounts that actually moved.
  actual('ACTUAL'),

  /// Typed by the person.
  manual('MANUAL'),

  /// A published rate for reference, not one a transaction used.
  reference('REFERENCE');

  const RateKind(this.wire);

  final String wire;

  static RateKind fromWire(String wire) =>
      values.firstWhere((kind) => kind.wire == wire);
}

/// A transaction's conversion between currencies, kept permanently: what it
/// was in [original], what it cost in [settled], and the rate used.
@immutable
class Conversion {
  const Conversion({
    required this.original,
    required this.settled,
    required this.rate,
    required this.kind,
  });

  final Money original;
  final Money settled;
  final ExchangeRate rate;
  final RateKind kind;
}
