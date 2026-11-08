import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../ledger/currency.dart';
import 'rate_book.dart';

/// Rates one provider published at one time: how many of each currency one
/// [base] buys, as decimal text.
class PublishedRates {
  const PublishedRates({
    required this.base,
    required this.effectiveAt,
    required this.rates,
  });

  final String base;
  final DateTime effectiveAt;
  final Map<String, String> rates;
}

/// Somewhere to get published exchange rates from.
abstract class RateProvider {
  /// The name saved with each rate, so its source can always be shown.
  String get name;

  Future<PublishedRates> latest();
}

/// ExchangeRate-API's free open endpoint: daily rates against the US dollar
/// for every currency Ranga supports, RWF and KES included, with no key.
/// Only currency codes are sent; nothing about the person or their money.
class OpenExchangeRateProvider implements RateProvider {
  const OpenExchangeRateProvider();

  static final Uri _endpoint = Uri.parse(
    'https://open.er-api.com/v6/latest/USD',
  );

  @override
  String get name => 'ExchangeRate-API';

  @override
  Future<PublishedRates> latest() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(_endpoint);
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Rates answered ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      return parse(body);
    } finally {
      client.close(force: true);
    }
  }

  /// Reads the endpoint's answer, keeping only the supported currencies. Each
  /// number is kept as the text it was sent as, so it stays exact.
  static PublishedRates parse(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    if (json['result'] != 'success') {
      throw const FormatException('The rates answer wasn\'t a success.');
    }
    final base = json['base_code'] as String;
    final seconds = json['time_last_update_unix'] as int;
    final all = json['rates'] as Map<String, dynamic>;
    return PublishedRates(
      base: base,
      effectiveAt: DateTime.fromMillisecondsSinceEpoch(
        seconds * 1000,
        isUtc: true,
      ),
      rates: {
        for (final currency in supportedCurrencies)
          if (all[currency.code] is num && currency.code != base)
            currency.code: (all[currency.code] as num).toString(),
      },
    );
  }
}

/// Keeps the cached rates fresh: on start, and each time the app comes back,
/// if the newest ones are older than [maxAge]. It never waits on the network
/// for anything else, and a failure only leaves the cached rates as they were.
class RateRefresher {
  RateRefresher(
    this.rates,
    this.provider, {
    this.maxAge = const Duration(hours: 12),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final RateBook rates;
  final RateProvider provider;
  final Duration maxAge;
  final DateTime Function() _now;

  /// Told when new rates are saved, so totals can be worked out again.
  final ValueNotifier<int> updated = ValueNotifier(0);

  AppLifecycleListener? _lifecycle;
  bool _isRefreshing = false;

  void start() {
    _lifecycle ??= AppLifecycleListener(onResume: refreshIfStale);
    unawaited(refreshIfStale());
  }

  void stop() {
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  /// Fetches new rates unless the cached ones are recent. Returns whether any
  /// were saved.
  Future<bool> refreshIfStale() async {
    final latest = rates.lastFetchedAt;
    // Rates publish once a day, so fetching again sooner finds nothing new.
    if (latest != null && _now().difference(latest) < maxAge) return false;
    if (_isRefreshing) return false;
    _isRefreshing = true;
    try {
      final published = await provider.latest();
      rates.save(
        provider: provider.name,
        base: published.base,
        effectiveAt: published.effectiveAt,
        rates: published.rates,
        fetchedAt: _now(),
      );
      updated.value++;
      return true;
    } on Object {
      // Offline or unavailable: the cached rates stay, with their age shown.
      return false;
    } finally {
      _isRefreshing = false;
    }
  }
}
