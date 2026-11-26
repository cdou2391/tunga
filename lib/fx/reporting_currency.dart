import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ledger/currency.dart';

/// Remembers the currency totals are shown in.
abstract class ReportingCurrencyStore {
  Future<String?> read();

  Future<void> write(String code);
}

class SecureReportingCurrencyStore implements ReportingCurrencyStore {
  const SecureReportingCurrencyStore({
    this._storage = const FlutterSecureStorage(),
  });

  static const String _key = 'tunga_reporting_currency_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String code) => _storage.write(key: _key, value: code);
}

/// Keeps the choice only while the app runs, for tests and previews.
class MemoryReportingCurrencyStore implements ReportingCurrencyStore {
  String? _code;

  @override
  Future<String?> read() async => _code;

  @override
  Future<void> write(String code) async => _code = code;
}

/// The currency net worth and other totals are shown in. It starts as RWF.
/// Changing it only changes what's shown: no balance or entry is converted.
class ReportingCurrency extends ChangeNotifier {
  ReportingCurrency({ReportingCurrencyStore? store})
    : store = store ?? MemoryReportingCurrencyStore();

  static const String fallback = 'RWF';

  final ReportingCurrencyStore store;
  String _code = fallback;

  String get code => _code;

  /// Applies the saved choice, if there's a supported one.
  Future<void> load() async {
    try {
      final saved = await store.read();
      if (saved != null && isSupportedCurrency(saved) && saved != _code) {
        _code = saved;
        notifyListeners();
      }
    } on Exception {
      // It stays as it is.
    }
  }

  Future<void> set(String code) async {
    if (!isSupportedCurrency(code) || code == _code) return;
    _code = code;
    notifyListeners();
    try {
      await store.write(code);
    } on Exception {
      // It still applies until the app closes.
    }
  }
}
