import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../backup/backup.dart';
import 'app_database.dart';

const String _keyName = 'tunga_database_key_v1';
const String _databaseFileName = 'tunga.db';

/// Reads or creates the database key.
///
/// A new key is only created when there is no database yet. If the database
/// exists and its key is missing, this throws rather than creating a new key,
/// because a new key could never open the existing data.
Future<String> loadDatabaseKey({
  required bool databaseExists,
  FlutterSecureStorage storage = const FlutterSecureStorage(),
}) async {
  final existing = await storage.read(key: _keyName);
  if (existing != null) return existing;

  if (databaseExists) {
    throw const DatabaseKeyException(
      'The database exists, but its key is missing from secure storage.',
    );
  }

  final key = generateDatabaseKey();
  await storage.write(key: _keyName, value: key);
  return key;
}

/// A random 256-bit key as 64 hexadecimal digits.
String generateDatabaseKey([Random? random]) {
  final source = random ?? Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 32; i++) {
    buffer.write(source.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Where the app's database lives on this device.
Future<String> deviceDatabasePath() async {
  final directory = await getApplicationSupportDirectory();
  return p.join(directory.path, _databaseFileName);
}

/// Checks a backup and prepares an inactive candidate. Returns its schema
/// version; [commitDeviceRestore] requires separate replacement consent.
Future<int> stageDeviceRestore(String backupPath, String password) async {
  final path = await deviceDatabasePath();
  final key = await loadDatabaseKey(databaseExists: File(path).existsSync());
  return stageRestore(
    backupPath: backupPath,
    password: password,
    stagedPath: stagedRestorePath(path),
    keyHex: key,
  );
}

/// Called only after the person taps Replace or confirms Undo.
Future<void> commitDeviceRestore() async =>
    commitStagedRestore(await deviceDatabasePath());

/// Removes an inactive candidate, also cancelling this attempt's committed
/// restore when committing or requesting a restart failed.
Future<void> discardDeviceRestore({bool committed = false}) async =>
    discardStagedRestore(await deviceDatabasePath(), committed: committed);

/// Whether a restore replaced data that can still be put back.
Future<bool> canUndoDeviceRestore() async =>
    File(beforeRestorePath(await deviceDatabasePath())).existsSync();

/// Prepares an inactive undo candidate; commit it after Undo consent.
Future<bool> stageDeviceUndoRestore() async {
  final path = await deviceDatabasePath();
  final key = await loadDatabaseKey(databaseExists: File(path).existsSync());
  return stageUndoRestore(livePath: path, keyHex: key);
}

/// Opens the app's database using its key from Android Keystore-backed storage.
/// Only an explicitly confirmed restore takes the data's place first.
Future<Database> openDeviceDatabase() async {
  final path = await deviceDatabasePath();
  final key = await loadDatabaseKey(
    databaseExists: [
      path,
      stagedRestorePath(path),
      '$path.restore',
      '$path.restore-unconfirmed',
      confirmedRestorePath(path),
      beforeRestorePath(path),
    ].any((file) => File(file).existsSync()),
  );
  applyStagedRestore(path, keyHex: key);
  return openAppDatabase(path: path, keyHex: key);
}
