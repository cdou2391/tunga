import 'package:sqlite3/sqlite3.dart';

/// The safety cushion the person keeps aside in each currency, for To spend.
///
/// Kept in `app_settings`, so it's encrypted and in backups. Not set is
/// different from set to zero: without one, To spend says its figure is
/// provisional. A cushion is only a number To spend leaves out; it holds no
/// money and moves none.
class SafetyCushions {
  SafetyCushions(this._db);

  final Database _db;

  static const String _prefix = 'to_spend.cushion.';

  /// The cushion in [currency], or null when it isn't set.
  int? of(String currency) {
    final value = _db.select('SELECT value FROM app_settings WHERE key = ?', [
      '$_prefix$currency',
    ]).firstOrNull?['value'];
    return value is String ? int.tryParse(value) : null;
  }

  /// Every cushion set, by currency.
  Map<String, int> all() => {
    for (final row in _db.select(
      "SELECT key, value FROM app_settings WHERE key LIKE '$_prefix%'",
    ))
      (row['key'] as String).substring(_prefix.length): ?int.tryParse(
        row['value'] as String,
      ),
  };

  /// Sets the cushion in [currency], zero included; null means not set.
  void set(String currency, int? minor) {
    if (minor != null && minor < 0) {
      throw ArgumentError.value(minor, 'minor', "A cushion can't be negative");
    }
    final key = '$_prefix$currency';
    if (minor == null) {
      _db.execute('DELETE FROM app_settings WHERE key = ?', [key]);
      return;
    }
    _db.execute(
      'INSERT INTO app_settings (key, value) VALUES (?, ?) '
      'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
      [key, '$minor'],
    );
  }
}
