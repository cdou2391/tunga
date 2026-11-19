import 'package:flutter/foundation.dart' show immutable;
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'exchange_rate.dart';

/// A published rate from the cache, with where it came from and when it
/// applied, so its age can always be shown.
@immutable
class CachedRate {
  const CachedRate({
    required this.rate,
    required this.provider,
    required this.effectiveAt,
  });

  final ExchangeRate rate;
  final String provider;
  final DateTime effectiveAt;
}

/// Published exchange rates, cached on the phone so they work offline. These
/// are reference rates: a transaction keeps the rate it actually used.
class RateBook {
  RateBook(this._db);

  final Database _db;
  static const _uuid = Uuid();

  /// Saves the rates [provider] published at [effectiveAt], as decimal text:
  /// how many of each quote currency one [base] buys. Saving the same ones
  /// twice changes nothing. A rate that isn't a positive decimal is skipped.
  void save({
    required String provider,
    required String base,
    required DateTime effectiveAt,
    required Map<String, String> rates,
    DateTime? fetchedAt,
  }) {
    final effective = effectiveAt.toUtc().toIso8601String();
    final fetched = (fetchedAt ?? DateTime.now()).toUtc().toIso8601String();
    _db.execute('BEGIN');
    try {
      for (final MapEntry(key: quote, value: text) in rates.entries) {
        if (quote == base) continue;
        final rate = ExchangeRate.tryParse(base, quote, text);
        if (rate == null) continue;
        _db.execute(
          'INSERT OR IGNORE INTO exchange_rates (id, base_currency, '
          'quote_currency, rate, provider, effective_at, fetched_at) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            _uuid.v4(),
            base,
            quote,
            rate.toDecimalString(),
            provider,
            effective,
            fetched,
          ],
        );
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// When rates were last fetched, or null if they never were.
  DateTime? get lastFetchedAt {
    final row = _db
        .select('SELECT MAX(fetched_at) AS at FROM exchange_rates')
        .single;
    final at = row['at'] as String?;
    return at == null ? null : DateTime.parse(at);
  }

  /// When the newest saved rates applied, or null if there are none.
  DateTime? get latestAt {
    final row = _db
        .select('SELECT MAX(effective_at) AS at FROM exchange_rates')
        .single;
    final at = row['at'] as String?;
    return at == null ? null : DateTime.parse(at);
  }

  /// The newest rate from [base] to [quote]: published that way, the other way
  /// round, or worked out through a currency both were published against at
  /// the same time. Null if there's no way to get one.
  CachedRate? latest(String base, String quote) => _newest(base, quote, null);

  /// The newest rate from [base] to [quote] that applied at or before [at],
  /// worked out the same ways as [latest]. Null if none had applied by then:
  /// a later rate is never used for an earlier day.
  CachedRate? asOf(String base, String quote, DateTime at) =>
      _newest(base, quote, at.toUtc().toIso8601String());

  /// The oldest rate Ranga has from [base] to [quote], worked out the same
  /// ways as [latest]: the nearest there is to a day before rates were first
  /// fetched.
  CachedRate? earliest(String base, String quote) =>
      _newest(base, quote, null, oldest: true);

  CachedRate? _newest(
    String base,
    String quote,
    String? until, {
    bool oldest = false,
  }) {
    if (base == quote) {
      throw ArgumentError('A rate is between two different currencies.');
    }
    final candidates = <CachedRate>[
      ?_direct(base, quote, until, oldest: oldest),
      ?_direct(quote, base, until, oldest: oldest)?.inverted,
      ?_cross(base, quote, until, oldest: oldest),
    ];
    if (candidates.isEmpty) return null;
    candidates.sort(
      (a, b) => oldest
          ? a.effectiveAt.compareTo(b.effectiveAt)
          : b.effectiveAt.compareTo(a.effectiveAt),
    );
    return candidates.first;
  }

  CachedRate? _direct(
    String base,
    String quote,
    String? until, {
    bool oldest = false,
  }) {
    final rows = _db.select(
      '''
      SELECT rate, provider, effective_at FROM exchange_rates
      WHERE base_currency = ? AND quote_currency = ?
        AND (? IS NULL OR effective_at <= ?)
      ORDER BY effective_at ${oldest ? 'ASC' : 'DESC'}
      LIMIT 1
      ''',
      [base, quote, until, until],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return CachedRate(
      rate: ExchangeRate.tryParse(base, quote, row['rate'] as String)!,
      provider: row['provider'] as String,
      effectiveAt: DateTime.parse(row['effective_at'] as String),
    );
  }

  /// [base] to [quote] through a shared currency, from rates that one provider
  /// published together.
  CachedRate? _cross(
    String base,
    String quote,
    String? until, {
    bool oldest = false,
  }) {
    final rows = _db.select(
      '''
      SELECT a.base_currency AS via, a.rate AS to_base, b.rate AS to_quote,
             a.provider, a.effective_at
      FROM exchange_rates a
      JOIN exchange_rates b
        ON b.base_currency = a.base_currency
       AND b.provider = a.provider
       AND b.effective_at = a.effective_at
      WHERE a.quote_currency = ? AND b.quote_currency = ?
        AND (? IS NULL OR a.effective_at <= ?)
      ORDER BY a.effective_at ${oldest ? 'ASC' : 'DESC'}
      LIMIT 1
      ''',
      [base, quote, until, until],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final via = row['via'] as String;
    final viaToBase = ExchangeRate.tryParse(
      via,
      base,
      row['to_base'] as String,
    )!;
    final viaToQuote = ExchangeRate.tryParse(
      via,
      quote,
      row['to_quote'] as String,
    )!;
    return CachedRate(
      rate: viaToBase.inverse.then(viaToQuote),
      provider: row['provider'] as String,
      effectiveAt: DateTime.parse(row['effective_at'] as String),
    );
  }
}

extension on CachedRate {
  CachedRate get inverted => CachedRate(
    rate: rate.inverse,
    provider: provider,
    effectiveAt: effectiveAt,
  );
}
