import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../data/database/migrations.dart';

/// The shortest password a backup takes.
const int backupMinPasswordLength = 8;

/// Why a backup can't be restored.
enum BackupError {
  /// The password is wrong, or the file isn't a Ranga backup.
  cantOpen,

  /// The backup was made by a newer version of the app.
  newerVersion,
}

class BackupException implements Exception {
  const BackupException(this.error);

  final BackupError error;

  @override
  String toString() => 'BackupException: ${error.name}';
}

/// Where a restored copy waits until the app next opens its data.
String stagedRestorePath(String livePath) => '$livePath.restore';

/// Where the data replaced by a restore is kept.
String beforeRestorePath(String livePath) => '$livePath.before-restore.bak';

/// Writes the whole of [db] to [path], encrypted with [password] rather than
/// the device's key, so it can be opened on another phone.
void writeBackup(Database db, String path, String password) {
  if (password.length < backupMinPasswordLength) {
    throw ArgumentError('The password is too short.');
  }
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
  final version = db.userVersion;
  db.execute('ATTACH DATABASE ? AS backup KEY ?', [path, password]);
  try {
    db.select("SELECT sqlcipher_export('backup')");
    db.execute('PRAGMA backup.user_version = $version');
  } finally {
    db.execute('DETACH DATABASE backup');
  }
}

/// Opens the backup at [backupPath] with [password], checks it, and writes it
/// to [stagedPath] encrypted with the device key [keyHex]. The live data isn't
/// touched; [applyStagedRestore] swaps it in before the data is next opened.
///
/// Returns the backup's schema version.
int stageRestore({
  required String backupPath,
  required String password,
  required String stagedPath,
  required String keyHex,
  int latestVersion = -1,
}) {
  final latest = latestVersion < 0 ? appMigrations.length : latestVersion;
  final staged = File(stagedPath);
  if (staged.existsSync()) staged.deleteSync();
  // Opened for writing only so the staged copy can be attached; the backup
  // itself is a temporary copy, and nothing is written to it.
  final backup = sqlite3.open(backupPath);
  try {
    backup.execute("PRAGMA key = '${password.replaceAll("'", "''")}'");
    final int version;
    try {
      final tables = backup.select(
        "SELECT count(*) AS n FROM sqlite_master "
        "WHERE type = 'table' AND name IN ('ledger_accounts', "
        "'tracked_accounts', 'ledger_entries')",
      );
      if (tables.single['n'] != 3) {
        throw const BackupException(BackupError.cantOpen);
      }
      final check = backup.select('PRAGMA quick_check');
      if (check.single.values.single != 'ok') {
        throw const BackupException(BackupError.cantOpen);
      }
      version = backup.userVersion;
    } on SqliteException {
      throw const BackupException(BackupError.cantOpen);
    }
    if (version < 1) throw const BackupException(BackupError.cantOpen);
    if (version > latest) {
      throw const BackupException(BackupError.newerVersion);
    }
    // Anything else, such as an extra trigger, would run inside the app.
    if (!_sameSchema(_schemaOf(backup), _expectedSchema(version))) {
      throw const BackupException(BackupError.cantOpen);
    }
    backup.execute("ATTACH DATABASE ? AS staged KEY \"x'$keyHex'\"", [
      stagedPath,
    ]);
    try {
      backup.select("SELECT sqlcipher_export('staged')");
      backup.execute('PRAGMA staged.user_version = $version');
    } finally {
      backup.execute('DETACH DATABASE staged');
    }
    return version;
  } catch (_) {
    if (staged.existsSync()) staged.deleteSync();
    rethrow;
  } finally {
    backup.close();
  }
}

/// The tables, indexes, triggers and views [db] has, each with its SQL.
Set<String> _schemaOf(Database db) => {
  for (final row in db.select(
    "SELECT type, name, sql FROM sqlite_master "
    "WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'",
  ))
    '${row['type']} ${row['name']} '
        '${(row['sql'] as String).replaceAll(RegExp(r'\s+'), ' ').trim()}',
};

/// What Ranga's own migrations make at [version].
Set<String> _expectedSchema(int version) {
  final db = sqlite3.openInMemory();
  try {
    for (final migration in appMigrations.take(version)) {
      for (final statement in migration) {
        db.execute(statement);
      }
    }
    return _schemaOf(db);
  } finally {
    db.close();
  }
}

bool _sameSchema(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

/// Stages the data a restore replaced, so it comes back on the next start.
/// Returns false if there's none.
bool stageUndoRestore({required String livePath, required String keyHex}) {
  final aside = beforeRestorePath(livePath);
  if (!File(aside).existsSync()) return false;
  final stagedPath = stagedRestorePath(livePath);
  final staged = File(stagedPath);
  if (staged.existsSync()) staged.deleteSync();
  final db = sqlite3.open(aside);
  try {
    db.execute("PRAGMA key = \"x'$keyHex'\"");
    final version = db.userVersion;
    db.execute("ATTACH DATABASE ? AS staged KEY \"x'$keyHex'\"", [stagedPath]);
    try {
      db.select("SELECT sqlcipher_export('staged')");
      db.execute('PRAGMA staged.user_version = $version');
    } finally {
      db.execute('DETACH DATABASE staged');
    }
    return true;
  } catch (_) {
    if (staged.existsSync()) staged.deleteSync();
    rethrow;
  } finally {
    db.close();
  }
}

/// If a restore is waiting, moves the current data aside, with its journal,
/// and puts the restored copy in its place. Call before opening [livePath].
///
/// Returns whether a restore was applied.
bool applyStagedRestore(String livePath) {
  final staged = File(stagedRestorePath(livePath));
  if (!staged.existsSync()) return false;
  final aside = beforeRestorePath(livePath);
  for (final suffix in const ['', '-wal', '-shm']) {
    final old = File('$aside$suffix');
    if (old.existsSync()) old.deleteSync();
  }
  // The journal holds writes not yet in the main file, so it moves too.
  for (final suffix in const ['', '-wal', '-shm']) {
    final live = File('$livePath$suffix');
    if (live.existsSync()) live.renameSync('$aside$suffix');
  }
  staged.renameSync(livePath);
  return true;
}
