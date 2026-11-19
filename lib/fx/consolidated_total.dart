import 'package:flutter/foundation.dart' show immutable;

import '../ledger/currency.dart';
import 'rate_book.dart';

/// Amounts in several currencies added up in one, for reporting only. Nothing
/// stored changes: each account keeps its balance in its own currency.
@immutable
class ConsolidatedTotal {
  const ConsolidatedTotal({
    required this.total,
    required this.missing,
    this.ratesAsOf,
  });

  /// The sum of every amount that could be converted.
  final Money total;

  /// Currencies with no rate, whose amounts aren't in [total].
  final List<String> missing;

  /// When the oldest rate used applied, or null if no rate was needed.
  final DateTime? ratesAsOf;

  /// Whether every amount is in [total].
  bool get isComplete => missing.isEmpty;
}

/// [amounts], one per currency, in [currency], converted with the newest
/// cached rates. A currency with no rate is left out and listed, rather than
/// guessed.
ConsolidatedTotal consolidate(
  Map<String, int> amounts,
  String currency,
  RateBook rates,
) {
  var total = Money.zero(currency);
  final missing = <String>[];
  DateTime? oldest;
  for (final MapEntry(key: code, value: minor) in amounts.entries) {
    if (code == currency) {
      total += Money(minor, code);
      continue;
    }
    if (minor == 0) continue;
    final cached = rates.latest(code, currency);
    if (cached == null) {
      missing.add(code);
      continue;
    }
    total += cached.rate.convert(Money(minor, code));
    if (oldest == null || cached.effectiveAt.isBefore(oldest)) {
      oldest = cached.effectiveAt;
    }
  }
  return ConsolidatedTotal(total: total, missing: missing, ratesAsOf: oldest);
}

/// [amounts] as one figure in [currency], when they're in more than one
/// currency and every one has a rate. Null otherwise: one currency shows as
/// it is, and a missing rate leaves each currency on its own rather than
/// guessing.
ConsolidatedTotal? combinedTotal(
  Map<String, int> amounts,
  String currency,
  RateBook rates,
) {
  final present = {
    for (final MapEntry(:key, :value) in amounts.entries)
      if (value != 0) key: value,
  };
  if (present.length < 2) return null;
  final total = consolidate(present, currency, rates);
  return total.isComplete ? total : null;
}
