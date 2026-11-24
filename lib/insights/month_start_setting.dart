import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'month_bounds.dart';

/// Remembers the day months start on.
abstract class MonthStartStore {
  Future<String?> read();

  Future<void> write(String value);
}

class SecureMonthStartStore implements MonthStartStore {
  const SecureMonthStartStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'ranga_month_start_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
}

/// Keeps the choice only while the app runs, for tests and previews.
class MemoryMonthStartStore implements MonthStartStore {
  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async => _value = value;
}

/// The day months start on: the 1st, or payday on the 25th. It only changes
/// how money is grouped into months; nothing recorded changes.
class MonthStartSetting extends ChangeNotifier {
  MonthStartSetting({MonthStartStore? store})
    : store = store ?? MemoryMonthStartStore();

  final MonthStartStore store;

  MonthStart get start => monthStart;

  /// Applies the saved choice, if there is one.
  Future<void> load() async {
    try {
      final saved = await store.read();
      final chosen = MonthStart.values
          .where((start) => start.name == saved)
          .firstOrNull;
      if (chosen != null && chosen != monthStart) {
        monthStart = chosen;
        notifyListeners();
      }
    } on Exception {
      // It stays as it is.
    }
  }

  Future<void> set(MonthStart start) async {
    if (start == monthStart) return;
    monthStart = start;
    notifyListeners();
    try {
      await store.write(start.name);
    } on Exception {
      // It still applies until the app closes.
    }
  }
}
