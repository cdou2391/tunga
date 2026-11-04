import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'migrations.dart';

/// The database file can't be opened with the key provided.
class DatabaseKeyException implements Exception {
  const DatabaseKeyException(this.message);

  final String message;

  @override
  String toString() => 'DatabaseKeyException: $message';
}

/// The running build can't safely open this database.
class DatabaseOpenException implements Exception {
  const DatabaseOpenException(this.message);

  final String message;

  @override
  String toString() => 'DatabaseOpenException: $message';
}

/// Opens the encrypted database at [path] and brings its schema up to date.
///
/// [keyHex] is a raw 256-bit key as 64 hexadecimal characters. An existing
/// database is copied before any migration runs, so a failed upgrade can be
/// recovered. The copy is encrypted with the same key.
Database openAppDatabase({
  required String path,
  required String keyHex,
  List<Migration> migrations = appMigrations,
}) {
  if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(keyHex)) {
    throw const DatabaseKeyException('The key must be 64 hexadecimal digits.');
  }

  final db = sqlite3.open(path);
  try {
    // Refuse to run on a build without encryption instead of silently writing
    // plain text to disk.
    final cipher = db.select('PRAGMA cipher_version');
    if (cipher.isEmpty) {
      throw const DatabaseOpenException('This build has no SQLCipher.');
    }

    db.execute("PRAGMA key = \"x'$keyHex'\"");
    try {
      db.select('SELECT count(*) FROM sqlite_master');
    } on SqliteException {
      throw const DatabaseKeyException('The key does not open this database.');
    }

    db.execute('PRAGMA foreign_keys = ON');
    db.execute('PRAGMA journal_mode = WAL');
    _migrate(db, path, migrations);
    return db;
  } catch (_) {
    db.close();
    rethrow;
  }
}

/// The path of the copy taken before upgrading to [version].
String migrationBackupPath(String path, int version) =>
    '$path.before-v$version.bak';

void _migrate(Database db, String path, List<Migration> migrations) {
  final current = db.userVersion;
  final latest = migrations.length;

  if (current > latest) {
    throw DatabaseOpenException(
      'This database is version $current, but this app only supports up to '
      'version $latest.',
    );
  }
  if (current == latest) return;

  if (current > 0) {
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    File(path).copySync(migrationBackupPath(path, latest));
  }

  // Rebuilding a table needs foreign keys off, and this can't change inside a
  // transaction. Each migration proves they still hold before it commits.
  db.execute('PRAGMA foreign_keys = OFF');
  try {
    for (var version = current + 1; version <= latest; version++) {
      db.execute('BEGIN IMMEDIATE');
      try {
        migrations[version - 1].forEach(db.execute);
        if (db.select('PRAGMA foreign_key_check').isNotEmpty) {
          throw DatabaseOpenException(
            'Upgrading to version $version broke a foreign key.',
          );
        }
        db.userVersion = version;
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  } finally {
    db.execute('PRAGMA foreign_keys = ON');
  }
}
