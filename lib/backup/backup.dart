import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../data/database/migrations.dart';

/// The shortest password a backup takes.
const int backupMinPasswordLength = 8;

/// Why a backup can't be restored.
enum BackupError {
  /// The password is wrong, or the file isn't a tunga backup.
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

/// An unconfirmed candidate. Neither current nor older startup code applies it.
String stagedRestorePath(String livePath) => '$livePath.restore-candidate';

/// A complete restore that the person explicitly confirmed.
String confirmedRestorePath(String livePath) => '$livePath.restore-confirmed';

/// Where the data replaced by a restore is kept.
String beforeRestorePath(String livePath) => '$livePath.before-restore.bak';

/// Where a backup keeps the settings that live on the phone rather than in
/// the data, in its app_settings, so a restore can put them back.
const String _settingPrefix = 'backup.setting.';

/// Writes the whole of [db] to [path], encrypted with [password] rather than
/// the device's key, so it can be opened on another phone. [settings], those
/// kept on the phone, go into the backup only; [db] is left as it is.
void writeBackup(
  Database db,
  String path,
  String password, {
  Map<String, String> settings = const {},
}) {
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
    for (final MapEntry(:key, :value) in settings.entries) {
      db.execute(
        'INSERT INTO backup.app_settings (key, value) VALUES (?, ?) '
        'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
        ['$_settingPrefix$key', value],
      );
    }
  } finally {
    db.execute('DETACH DATABASE backup');
  }
}

/// The phone's settings a restored backup brought, waiting to be put back.
/// Empty if there's been no restore since, or the backup had none.
Map<String, String> restoredSettings(Database db) => {
  for (final row in db.select(
    "SELECT key, value FROM app_settings WHERE key LIKE '$_settingPrefix%'",
  ))
    (row['key'] as String).substring(_settingPrefix.length):
        row['value'] as String,
};

/// Once they're put back, so they're only put back once.
void forgetRestoredSettings(Database db) =>
    db.execute("DELETE FROM app_settings WHERE key LIKE '$_settingPrefix%'");

/// Opens the backup at [backupPath] with [password], checks it, and writes it
/// to [stagedPath] encrypted with the device key [keyHex]. The live data isn't
/// touched. Only [commitStagedRestore], after replacement consent, makes the
/// candidate eligible for [applyStagedRestore] on the next start.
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
  _deleteDatabaseFiles(stagedPath);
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
    _deleteDatabaseFiles(stagedPath);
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

/// What tunga's own migrations make at [version].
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

/// Prepares an inactive copy of the data a restore replaced. After Undo consent,
/// [commitStagedRestore] makes it eligible for the next start. False if absent.
bool stageUndoRestore({required String livePath, required String keyHex}) {
  final aside = beforeRestorePath(livePath);
  if (!File(aside).existsSync()) return false;
  final stagedPath = stagedRestorePath(livePath);
  _deleteDatabaseFiles(stagedPath);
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
    _deleteDatabaseFiles(stagedPath);
    rethrow;
  } finally {
    db.close();
  }
}

/// Arms a fully written candidate only after explicit Replace/Undo consent.
/// The rename is the commit point: an interrupted validation never creates a
/// confirmed file, and an interrupted confirmed restore stays eligible.
void commitStagedRestore(String livePath) {
  File(stagedRestorePath(livePath)).renameSync(confirmedRestorePath(livePath));
}

/// Discards a candidate; [committed] also cancels this attempt's confirmed
/// restore if committing or requesting a restart failed.
void discardStagedRestore(String livePath, {bool committed = false}) {
  _deleteDatabaseFiles(stagedRestorePath(livePath));
  if (committed) _deleteDatabaseFiles(confirmedRestorePath(livePath));
}

void _deleteDatabaseFiles(String path) {
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    final file = File('$path$suffix');
    if (file.existsSync()) file.deleteSync();
  }
}

/// Applies only a confirmed restore. Call before opening [livePath].
///
/// Checkpointing first keeps committed WAL writes in the old main file. A
/// complete encrypted undo copy is installed before the confirmed file is
/// renamed over the live file. Until that final rename, live data stays in
/// place; after it, the missing confirmed file prevents a second replacement.
///
/// Returns whether a restore was applied.
bool applyStagedRestore(String livePath, {required String keyHex}) {
  _recoverLegacyRestore(livePath);
  final confirmed = File(confirmedRestorePath(livePath));
  if (!confirmed.existsSync()) return false;
  if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(keyHex)) {
    throw ArgumentError('The key must be 64 hexadecimal digits.');
  }
  final live = File(livePath);
  final aside = beforeRestorePath(livePath);
  if (live.existsSync()) {
    final db = sqlite3.open(livePath);
    try {
      if (db.select('PRAGMA cipher_version').isEmpty) {
        throw const FileSystemException('This build has no SQLCipher.');
      }
      db.execute("PRAGMA key = \"x'$keyHex'\"");
      db.select('SELECT count(*) FROM sqlite_master');
      final checkpoint = db.select('PRAGMA wal_checkpoint(TRUNCATE)');
      if (checkpoint.single.values.first != 0) {
        throw FileSystemException('The database is still in use.', livePath);
      }
    } finally {
      db.close();
    }
    // No live connection may remain while startup is replacing the file.
    final wal = File('$livePath-wal');
    if (wal.existsSync() && wal.lengthSync() != 0) {
      throw FileSystemException(
        'The database journal is still in use.',
        livePath,
      );
    }
    for (final suffix in const ['-wal', '-shm']) {
      final journal = File('$livePath$suffix');
      if (journal.existsSync()) journal.deleteSync();
    }
    final undo = live.copySync('$aside.tmp');
    // Old undo journals must not be paired with the newly copied main file.
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final journal = File('$aside$suffix');
      if (journal.existsSync()) journal.deleteSync();
    }
    undo.renameSync(aside);
  }
  confirmed.renameSync(livePath);
  return true;
}

// Older versions moved the main file before its WAL. If that was interrupted,
// put the original data back; never treat the old unconfirmed candidate as
// permission to replace it. Move the main file last so recovery is repeatable.
void _recoverLegacyRestore(String livePath) {
  final legacy = File('$livePath.restore');
  if (!legacy.existsSync()) return;
  final aside = beforeRestorePath(livePath);
  if (!File(livePath).existsSync() && File(aside).existsSync()) {
    for (final suffix in const ['-wal', '-shm']) {
      if (File('$aside$suffix').existsSync() &&
          File('$livePath$suffix').existsSync()) {
        throw FileSystemException('Conflicting restore journals.', livePath);
      }
    }
    for (final suffix in const ['-wal', '-shm', '']) {
      final old = File('$aside$suffix');
      if (old.existsSync()) old.renameSync('$livePath$suffix');
    }
  }
  // Keep the old candidate for recovery, outside the name old startup consumes.
  legacy.renameSync('$livePath.restore-unconfirmed');
}
