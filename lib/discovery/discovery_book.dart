import 'package:sqlite3/sqlite3.dart';

/// Remembers what happened to the suggestions tunga makes, and picks the one
/// Home shows. Suggestions themselves are worked out afresh from the records
/// each time; only the person's answers are kept.
class DiscoveryBook {
  DiscoveryBook(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Database _db;
  final DateTime Function() _now;

  /// At most one new suggestion on Home in this long.
  static const Duration newEvery = Duration(hours: 24);

  /// How long Remind me later puts one off.
  static const Duration snoozeFor = Duration(days: 7);

  static const String _settingKey = 'discovery_suggestions';

  /// Whether Home shows suggestions. On, unless turned off.
  bool get isOn =>
      _db.select('SELECT value FROM app_settings WHERE key = ?', [
        _settingKey,
      ]).firstOrNull?['value'] !=
      'off';

  void setOn(bool on) => _db.execute(
    'INSERT INTO app_settings (key, value) VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    [_settingKey, on ? 'on' : 'off'],
  );

  /// Of [keys], most important first, the one for Home, or null.
  ///
  /// The one already showing stays until it's answered or no longer applies.
  /// Otherwise the first not yet answered becomes the one showing, but only
  /// when none was first shown in the last [newEvery].
  String? pick(List<String> keys) {
    if (!isOn || keys.isEmpty) return null;
    final now = _now().toUtc();
    final rows = {
      for (final row in _db.select('SELECT * FROM discovery_suggestions'))
        row['key'] as String: row,
    };
    bool isOpen(String key) => _isOpen(rows[key], now);

    final open = keys.where(isOpen).toList();
    for (final key in open) {
      if (rows[key]?['state'] == 'SHOWN') return key;
    }
    if (open.isEmpty) return null;
    final lastShown = rows.values
        .map((row) => row['shown_at'] as String?)
        .nonNulls
        .map(DateTime.parse)
        .fold<DateTime?>(
          null,
          (latest, at) => latest == null || at.isAfter(latest) ? at : latest,
        );
    if (lastShown != null && now.difference(lastShown) < newEvery) return null;
    final key = open.first;
    _set(key, 'SHOWN', shownAt: now);
    return key;
  }

  /// Whether [key] may be suggested where it applies, such as on the
  /// transaction it's about: suggestions are on, and it isn't turned down,
  /// acted on, or put off for now. Home's one-a-day limit doesn't apply.
  bool isOpen(String key) {
    if (!isOn) return false;
    final rows = _db.select(
      'SELECT * FROM discovery_suggestions WHERE key = ?',
      [key],
    );
    return _isOpen(rows.firstOrNull, _now().toUtc());
  }

  static bool _isOpen(Row? row, DateTime now) {
    if (row == null) return true;
    return switch (row['state']) {
      'SHOWN' => true,
      'SNOOZED' => !DateTime.parse(row['until'] as String).isAfter(now),
      _ => false,
    };
  }

  /// Puts [key] off for [snoozeFor].
  void snooze(String key) =>
      _set(key, 'SNOOZED', until: _now().toUtc().add(snoozeFor));

  /// Turned down: it isn't suggested again.
  void dismiss(String key) => _set(key, 'DISMISSED');

  /// Acted on, such as by saving the plan it suggested.
  void resolve(String key) => _set(key, 'DONE');

  void _set(String key, String state, {DateTime? until, DateTime? shownAt}) {
    final now = _now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO discovery_suggestions (key, state, until, shown_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT (key) DO UPDATE SET state = excluded.state, '
      'until = excluded.until, '
      'shown_at = coalesce(excluded.shown_at, shown_at), '
      'updated_at = excluded.updated_at',
      [key, state, until?.toIso8601String(), shownAt?.toIso8601String(), now],
    );
  }
}
