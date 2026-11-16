import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqlite3/sqlite3.dart';

/// Who's using the app.
class UserProfile {
  const UserProfile({required this.name, required this.phone});

  final String name;

  /// In its stored form, such as `250788123456`.
  final String phone;
}

/// Keeps the profile.
abstract class ProfileStore {
  /// The saved profile, or null if there isn't one yet.
  Future<UserProfile?> read();

  Future<void> save(UserProfile profile);
}

class SecureProfileStore implements ProfileStore {
  const SecureProfileStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'ranga_profile_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<UserProfile?> read() async {
    final saved = await _storage.read(key: _key);
    if (saved == null) return null;
    final fields = jsonDecode(saved) as Map<String, dynamic>;
    return UserProfile(
      name: fields['name'] as String,
      phone: fields['phone'] as String,
    );
  }

  @override
  Future<void> save(UserProfile profile) => _storage.write(
    key: _key,
    value: jsonEncode({'name': profile.name, 'phone': profile.phone}),
  );
}

/// Keeps the profile in the database, so it goes into backups and comes back
/// with a restore. A profile saved before this is read from [earlier] and
/// moved over the first time it's asked for.
class DatabaseProfileStore implements ProfileStore {
  DatabaseProfileStore(this._db, {this.earlier});

  static const String _nameKey = 'profile.name';
  static const String _phoneKey = 'profile.phone';

  final Database _db;

  /// Where the profile was kept before, if anywhere.
  final ProfileStore? earlier;

  @override
  Future<UserProfile?> read() async {
    final rows = {
      for (final row in _db.select(
        'SELECT key, value FROM app_settings WHERE key IN (?, ?)',
        [_nameKey, _phoneKey],
      ))
        row['key'] as String: row['value'] as String,
    };
    final name = rows[_nameKey];
    final phone = rows[_phoneKey];
    if (name != null && phone != null) {
      return UserProfile(name: name, phone: phone);
    }
    final UserProfile? before;
    try {
      before = await earlier?.read();
    } on Object {
      return null;
    }
    if (before != null) await save(before);
    return before;
  }

  @override
  Future<void> save(UserProfile profile) async {
    _db.execute('BEGIN IMMEDIATE');
    try {
      for (final (key, value) in [
        (_nameKey, profile.name),
        (_phoneKey, profile.phone),
      ]) {
        _db.execute(
          'INSERT INTO app_settings (key, value) VALUES (?, ?) '
          'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
          [key, value],
        );
      }
      _db.execute('COMMIT');
    } on Object {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }
}
