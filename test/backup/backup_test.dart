import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/backup/backup.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';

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
    other = Directory.systemTemp.createTempSync('tunga_restore_');
    backupPath = p.join(other.path, 'backup.tunga');
  });

  tearDown(() {
    source.dispose();
    other.deleteSync(recursive: true);
  });

  void stageCandidate(String livePath) {
    writeBackup(source.db, backupPath, _password);
    stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(livePath),
      keyHex: _otherKey,
    );
  }

  String originalData() {
    final path = p.join(other.path, 'tunga.db');
    final db = openAppDatabase(path: path, keyHex: _otherKey);
    Ledger(db).createAccount(
      name: 'Original',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 7,
    );
    db.close();
    return path;
  }

  void expectOriginal(String path) {
    final db = openAppDatabase(path: path, keyHex: _otherKey);
    try {
      final ledger = Ledger(db);
      final account = ledger.accounts().single;
      expect(account.name, 'Original');
      expect(ledger.balanceOf(account.id), 7);
    } finally {
      db.close();
    }
  }

  void expectRestored(String path) {
    final db = openAppDatabase(path: path, keyHex: _otherKey);
    try {
      expect(Ledger(db).balanceOf(wallet), 42000);
      expect(Ledger(db).accounts().map((a) => a.name), ['Card', 'Wallet']);
    } finally {
      db.close();
    }
  }

  // Copy a committed WAL while its source connection is still open, as after
  // process termination without a close/checkpoint. All data is fabricated.
  String originalDataWithWal() {
    final seedPath = p.join(other.path, 'wal-seed.db');
    final db = openAppDatabase(path: seedPath, keyHex: _otherKey);
    final path = p.join(other.path, 'tunga.db');
    try {
      db.execute('PRAGMA wal_autocheckpoint = 0');
      db.select('PRAGMA wal_checkpoint(TRUNCATE)');
      Ledger(db).createAccount(
        name: 'Original',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 7,
      );
      expect(File('$seedPath-wal').lengthSync(), greaterThan(0));
      for (final suffix in const ['', '-wal', '-shm']) {
        final file = File('$seedPath$suffix');
        if (file.existsSync()) file.copySync('$path$suffix');
      }
    } finally {
      db.close();
    }
    return path;
  }

  for (final legacy in [false, true]) {
    test(
      'a ${legacy ? 'legacy' : 'new'} unconfirmed candidate never replaces live data',
      () {
        final livePath = originalData();
        stageCandidate(livePath);
        if (legacy) {
          File(stagedRestorePath(livePath)).renameSync('$livePath.restore');
        }

        expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
        expectOriginal(livePath);
        expect(
          File(
            legacy
                ? '$livePath.restore-unconfirmed'
                : stagedRestorePath(livePath),
          ).existsSync(),
          isTrue,
        );
        expect(File('$livePath.restore').existsSync(), isFalse);
        expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);

        // A later startup must still require the same explicit consent.
        expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
        expectOriginal(livePath);
      },
    );
  }

  test(
    'a legacy candidate is isolated even when a newer restore was confirmed',
    () {
      final livePath = originalData();
      File('$livePath.restore')
          .writeAsStringSync('legacy unconfirmed candidate');
      stageCandidate(livePath);
      commitStagedRestore(livePath);

      expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
      expect(File('$livePath.restore').existsSync(), isFalse);
      expect(File('$livePath.restore-unconfirmed').existsSync(), isTrue);
      expectRestored(livePath);
      expectOriginal(beforeRestorePath(livePath));
    },
  );

  test('consent commits the candidate and startup consumes it only once', () {
    final livePath = originalData();
    stageCandidate(livePath);
    commitStagedRestore(livePath);
    expect(File(stagedRestorePath(livePath)).existsSync(), isFalse);
    expectOriginal(livePath);

    expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
    expectRestored(livePath);
    expectOriginal(beforeRestorePath(livePath));
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
    expectOriginal(beforeRestorePath(livePath));
  });

  test('cancelling a confirmed attempt disarms its next-start replacement', () {
    final livePath = originalData();
    stageCandidate(livePath);
    commitStagedRestore(livePath);
    discardStagedRestore(livePath, committed: true);

    expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
    expectOriginal(livePath);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
  });

  test(
    'discarding an inactive candidate preserves a previously confirmed restore',
    () {
      final livePath = originalData();
      stageCandidate(livePath);
      commitStagedRestore(livePath);
      stageCandidate(livePath);
      discardStagedRestore(livePath);

      expect(File(stagedRestorePath(livePath)).existsSync(), isFalse);
      expect(File(confirmedRestorePath(livePath)).existsSync(), isTrue);
      expectOriginal(livePath);
    },
  );

  test('a missing candidate cannot be committed', () {
    final livePath = originalData();
    expect(
      () => commitStagedRestore(livePath),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expectOriginal(livePath);
  });

  test('restore checkpoints committed WAL data into a complete undo copy', () {
    final livePath = originalDataWithWal();
    stageCandidate(livePath);
    commitStagedRestore(livePath);

    expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
    expectRestored(livePath);
    expectOriginal(beforeRestorePath(livePath));
    expect(File('$livePath-wal').existsSync(), isFalse);
  });

  for (final undoReady in [false, true]) {
    test(
      'startup resumes safely with an interrupted ${undoReady ? 'completed' : 'partial'} undo copy',
      () {
        final livePath = originalData();
        stageCandidate(livePath);
        commitStagedRestore(livePath);
        final aside = beforeRestorePath(livePath);
        if (undoReady) {
          File(livePath).copySync(aside);
        } else {
          File('$aside.tmp').writeAsStringSync('incomplete encrypted copy');
        }

        expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
        expectRestored(livePath);
        expectOriginal(aside);
      },
    );
  }

  test('an interruption after replacement does not overwrite the undo copy on restart', () {
    final livePath = originalData();
    stageCandidate(livePath);
    commitStagedRestore(livePath);
    File(livePath).copySync(beforeRestorePath(livePath));
    File(confirmedRestorePath(livePath)).renameSync(livePath);

    expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
    expectRestored(livePath);
    expectOriginal(beforeRestorePath(livePath));
  });

  test(
    'an undo-copy failure leaves live data and the confirmed candidate intact',
    () {
      final livePath = originalData();
      stageCandidate(livePath);
      commitStagedRestore(livePath);
      final blocker = Directory(beforeRestorePath(livePath))..createSync();

      expect(
        () => applyStagedRestore(livePath, keyHex: _otherKey),
        throwsA(isA<FileSystemException>()),
      );
      expectOriginal(livePath);
      expect(File(confirmedRestorePath(livePath)).existsSync(), isTrue);

      blocker.deleteSync();
      expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
      expectRestored(livePath);
      expectOriginal(beforeRestorePath(livePath));
    },
  );

  test('a busy WAL checkpoint cannot replace live data', () {
    final livePath = originalDataWithWal();
    stageCandidate(livePath);
    commitStagedRestore(livePath);
    final writer = openAppDatabase(path: livePath, keyHex: _otherKey);
    try {
      writer.execute('BEGIN IMMEDIATE');
      expect(
        () => applyStagedRestore(livePath, keyHex: _otherKey),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(livePath).existsSync(), isTrue);
      expect(File(confirmedRestorePath(livePath)).existsSync(), isTrue);
      writer.execute('ROLLBACK');
    } finally {
      writer.close();
    }
    expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
    expectRestored(livePath);
    expectOriginal(beforeRestorePath(livePath));
  });

  for (var movedJournals = 0; movedJournals <= 2; movedJournals++) {
    test(
      'legacy interrupted swap with $movedJournals moved journals recovers original data without applying the candidate',
      () {
        final livePath = originalDataWithWal();
        stageCandidate(livePath);
        File(stagedRestorePath(livePath)).renameSync('$livePath.restore');
        final aside = beforeRestorePath(livePath);
        File(livePath).renameSync(aside);
        for (final suffix in const ['-wal', '-shm'].take(movedJournals)) {
          final journal = File('$livePath$suffix');
          if (journal.existsSync()) journal.renameSync('$aside$suffix');
        }

        expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
        expectOriginal(livePath);
        expect(File('$livePath.restore').existsSync(), isFalse);
        expect(File('$livePath.restore-unconfirmed').existsSync(), isTrue);
        expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
        expectOriginal(livePath);
      },
    );
  }

  test('a backup restores onto a device with another key', () {
    writeBackup(source.db, backupPath, _password);

    // A phone that already has its own data.
    final livePath = p.join(other.path, 'tunga.db');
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
    commitStagedRestore(livePath);
    expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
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

  test('the phone\'s settings travel in the backup, to be put back once', () {
    writeBackup(
      source.db,
      backupPath,
      _password,
      settings: {'darkMode': 'yes', 'monthStart': 'payday'},
    );
    // Only the backup has them.
    expect(restoredSettings(source.db), isEmpty);

    final livePath = p.join(other.path, 'tunga.db');
    stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(livePath),
      keyHex: _otherKey,
    );
    commitStagedRestore(livePath);
    applyStagedRestore(livePath, keyHex: _otherKey);

    final restored = openAppDatabase(path: livePath, keyHex: _otherKey);
    addTearDown(restored.close);
    expect(restoredSettings(restored), {
      'darkMode': 'yes',
      'monthStart': 'payday',
    });
    forgetRestoredSettings(restored);
    expect(restoredSettings(restored), isEmpty);
  });

  test('a backup made without settings brings none', () {
    final livePath = p.join(other.path, 'tunga.db');
    stageCandidate(livePath);
    commitStagedRestore(livePath);
    applyStagedRestore(livePath, keyHex: _otherKey);

    final restored = openAppDatabase(path: livePath, keyHex: _otherKey);
    addTearDown(restored.close);
    expect(restoredSettings(restored), isEmpty);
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

    final livePath = p.join(other.path, 'tunga.db');
    expect(
      stageRestore(
        backupPath: backupPath,
        password: _password,
        stagedPath: stagedRestorePath(livePath),
        keyHex: _otherKey,
      ),
      9,
    );
    commitStagedRestore(livePath);
    applyStagedRestore(livePath, keyHex: _otherKey);
    final restored = openAppDatabase(path: livePath, keyHex: _otherKey);
    addTearDown(restored.close);
    expect(restored.userVersion, appMigrations.length);
  });

  test('a backup with anything tunga didn\'t make is refused', () {
    writeBackup(source.db, backupPath, _password);
    // Someone adds a trigger that would run inside the app.
    final tampered = sqlite3.open(backupPath);
    tampered.execute("PRAGMA key = '${_password.replaceAll("'", "''")}'");
    tampered.execute(
      'CREATE TRIGGER sneaky AFTER INSERT ON ledger_entries '
      'BEGIN SELECT 1; END',
    );
    tampered.close();

    expect(
      () => stageRestore(
        backupPath: backupPath,
        password: _password,
        stagedPath: p.join(other.path, 'staged.db'),
        keyHex: _otherKey,
      ),
      throwsA(
        isA<BackupException>().having(
          (e) => e.error,
          'error',
          BackupError.cantOpen,
        ),
      ),
    );
    expect(File(p.join(other.path, 'staged.db')).existsSync(), isFalse);
  });

  test('a restore can be undone, bringing back what it replaced', () {
    writeBackup(source.db, backupPath, _password);
    final livePath = p.join(other.path, 'tunga.db');
    final live = openAppDatabase(path: livePath, keyHex: _otherKey);
    Ledger(live).createAccount(
      name: 'Old',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 7,
    );
    live.close();
    stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(livePath),
      keyHex: _otherKey,
    );
    commitStagedRestore(livePath);
    applyStagedRestore(livePath, keyHex: _otherKey);

    expect(stageUndoRestore(livePath: livePath, keyHex: _otherKey), isTrue);
    commitStagedRestore(livePath);
    applyStagedRestore(livePath, keyHex: _otherKey);

    final back = openAppDatabase(path: livePath, keyHex: _otherKey);
    addTearDown(back.close);
    expect(Ledger(back).accounts().single.name, 'Old');
  });

  test('with no restore, there\'s nothing to undo', () {
    final livePath = p.join(other.path, 'tunga.db');
    expect(stageUndoRestore(livePath: livePath, keyHex: _otherKey), isFalse);
  });

  test('nothing happens without a staged restore', () {
    final livePath = p.join(other.path, 'tunga.db');
    expect(applyStagedRestore(livePath, keyHex: _otherKey), isFalse);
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
