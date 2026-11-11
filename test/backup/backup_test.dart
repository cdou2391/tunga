import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ranga/backup/backup.dart';
import 'package:ranga/data/database/app_database.dart';
import 'package:ranga/data/database/migrations.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';

import '../support/test_database.dart';

const String _otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
const String _password = "correct horse's battery";

void main() {
  late TestDatabase source;
  late Directory other;
  late String backupPath;
  late String wallet;

  setUp(() {
    source = TestDatabase();
    final ledger = Ledger(source.db);
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 42000,
    );
    ledger.createAccount(
      name: 'Card',
      type: TrackedAccountType.creditCard,
      institution: 'Bank',
      openingBalanceMinor: 1000,
      creditLimitMinor: 50000,
    );
    other = Directory.systemTemp.createTempSync('ranga_restore_');
    backupPath = p.join(other.path, 'backup.ranga');
  });

  tearDown(() {
    source.dispose();
    other.deleteSync(recursive: true);
  });

  test('a backup restores onto a device with another key', () {
    writeBackup(source.db, backupPath, _password);

    // A phone that already has its own data.
    final livePath = p.join(other.path, 'ranga.db');
    final live = openAppDatabase(path: livePath, keyHex: _otherKey);
    Ledger(live).createAccount(
      name: 'Old',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 7,
    );
    live.close();

    final version = stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(livePath),
      keyHex: _otherKey,
    );
    expect(version, appMigrations.length);
    expect(applyStagedRestore(livePath), isTrue);
    expect(File(stagedRestorePath(livePath)).existsSync(), isFalse);

    final restored = openAppDatabase(path: livePath, keyHex: _otherKey);
    addTearDown(restored.close);
    final ledger = Ledger(restored);
    expect(ledger.accounts().map((a) => a.name), ['Card', 'Wallet']);
    expect(ledger.balanceOf(wallet), 42000);
    expect(
      ledger.accounts().firstWhere((a) => a.name == 'Card').creditLimitMinor,
      50000,
    );

    // The data it replaced is kept aside, still readable.
    final aside = openAppDatabase(
      path: beforeRestorePath(livePath),
      keyHex: _otherKey,
    );
    addTearDown(aside.close);
    expect(Ledger(aside).accounts().single.name, 'Old');
  });

  test('a backup is not readable with the device key', () {
    writeBackup(source.db, backupPath, _password);
    expect(
      () => openAppDatabase(path: backupPath, keyHex: testKey),
      throwsA(isA<DatabaseKeyException>()),
    );
  });

  test('a wrong password or another file is refused', () {
    writeBackup(source.db, backupPath, _password);
    final staged = p.join(other.path, 'staged.db');
    Matcher refused(BackupError error) =>
        throwsA(isA<BackupException>().having((e) => e.error, 'error', error));

    expect(
      () => stageRestore(
        backupPath: backupPath,
        password: 'not the password',
        stagedPath: staged,
        keyHex: _otherKey,
      ),
      refused(BackupError.cantOpen),
    );

    final text = p.join(other.path, 'notes.txt');
    File(text).writeAsStringSync('hello' * 1000);
    expect(
      () => stageRestore(
        backupPath: text,
        password: _password,
        stagedPath: staged,
        keyHex: _otherKey,
      ),
      refused(BackupError.cantOpen),
    );
    expect(File(staged).existsSync(), isFalse);
  });

  test('a backup from a newer version is refused', () {
    writeBackup(source.db, backupPath, _password);
    expect(
      () => stageRestore(
        backupPath: backupPath,
        password: _password,
        stagedPath: p.join(other.path, 'staged.db'),
        keyHex: _otherKey,
        latestVersion: appMigrations.length - 1,
      ),
      throwsA(
        isA<BackupException>().having(
          (e) => e.error,
          'error',
          BackupError.newerVersion,
        ),
      ),
    );
  });

  test('an older backup is brought up to date when opened', () {
    final oldPath = p.join(other.path, 'old.db');
    final old = openAppDatabase(
      path: oldPath,
      keyHex: testKey,
      migrations: appMigrations.take(9).toList(),
    );
    writeBackup(old, backupPath, _password);
    old.close();

    final livePath = p.join(other.path, 'ranga.db');
    expect(
      stageRestore(
        backupPath: backupPath,
        password: _password,
        stagedPath: stagedRestorePath(livePath),
        keyHex: _otherKey,
      ),
      9,
    );
    applyStagedRestore(livePath);
    final restored = openAppDatabase(path: livePath, keyHex: _otherKey);
    addTearDown(restored.close);
    expect(restored.userVersion, appMigrations.length);
  });

  test('nothing happens without a staged restore', () {
    final livePath = p.join(other.path, 'ranga.db');
    expect(applyStagedRestore(livePath), isFalse);
  });

  test('a short password is refused', () {
    expect(
      () => writeBackup(source.db, backupPath, 'short'),
      throwsArgumentError,
    );
  });

  test('the backup leaves the source untouched', () {
    writeBackup(source.db, backupPath, _password);
    expect(
      source.db.select('PRAGMA database_list').map((r) => r['name']),
      isNot(contains('backup')),
    );
    expect(Ledger(source.db).balanceOf(wallet), 42000);
  });
}
