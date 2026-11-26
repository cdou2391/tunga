import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/database_key.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

const String otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';

void main() {
  late Directory directory;
  late String path;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tunga_db_');
    path = p.join(directory.path, 'test.db');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  group('encryption', () {
    test('uses SQLCipher', () {
      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);

      expect(db.select('PRAGMA cipher_version').first.values.first, isNotEmpty);
    });

    test('the file on disk is not readable SQLite', () {
      openAppDatabase(path: path, keyHex: testKey).close();

      final header = File(path).readAsBytesSync().sublist(0, 15);
      expect(String.fromCharCodes(header), isNot('SQLite format 3'));
    });

    test('financial data does not appear in the file as plain text', () {
      final db = openAppDatabase(path: path, keyHex: testKey);
      db.execute(
        "INSERT INTO ledger_accounts (id, kind, name, currency, created_at) "
        "VALUES ('secret', 'ASSET', 'VERY-PRIVATE-NAME', 'RWF', 'now')",
      );
      db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
      db.close();

      final contents = String.fromCharCodes(File(path).readAsBytesSync());
      expect(contents.contains('VERY-PRIVATE-NAME'), isFalse);
    });

    test('reopens with the right key', () {
      openAppDatabase(path: path, keyHex: testKey).close();

      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);
      expect(db.userVersion, appMigrations.length);
    });

    test('rejects the wrong key', () {
      openAppDatabase(path: path, keyHex: testKey).close();

      expect(
        () => openAppDatabase(path: path, keyHex: otherKey),
        throwsA(isA<DatabaseKeyException>()),
      );
    });

    test('opening without a key can\'t read the data', () {
      openAppDatabase(path: path, keyHex: testKey).close();

      final db = sqlite3.open(path);
      addTearDown(db.close);
      expect(
        () => db.select('SELECT * FROM sqlite_master'),
        throwsA(isA<SqliteException>()),
      );
    });

    test('rejects a malformed key', () {
      for (final key in ['', 'abc', "x'; DROP TABLE accounts; --"]) {
        expect(
          () => openAppDatabase(path: path, keyHex: key),
          throwsA(isA<DatabaseKeyException>()),
        );
      }
      expect(File(path).existsSync(), isFalse);
    });

    test('generated keys are the right length and differ', () {
      final first = generateDatabaseKey();
      final second = generateDatabaseKey();

      expect(first, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(first, isNot(second));
    });
  });

  group('connection', () {
    test('turns on foreign keys', () {
      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);

      expect(db.select('PRAGMA foreign_keys').first.values.first, 1);
    });
  });

  group('migrations', () {
    const addNotes = [
      'CREATE TABLE notes (id TEXT NOT NULL PRIMARY KEY) STRICT',
    ];

    test('a new database needs no backup', () {
      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);

      expect(db.userVersion, appMigrations.length);
      expect(
        File(migrationBackupPath(path, appMigrations.length)).existsSync(),
        isFalse,
      );
    });

    test('seeds the system accounts', () {
      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);

      final keys = db
          .select(
            'SELECT system_key FROM ledger_accounts '
            'WHERE system_key IS NOT NULL ORDER BY system_key',
          )
          .map((row) => row['system_key'])
          .toList();
      expect(keys, [
        'balance_adjustments',
        'currency_exchange',
        'fees',
        'loan_principal',
        'opening_balances',
        'uncategorized_expense',
        'uncategorized_income',
      ]);
    });

    test('an upgrade keeps data and leaves an encrypted backup', () {
      final first = openAppDatabase(path: path, keyHex: testKey);
      first.execute(
        "INSERT INTO ledger_accounts (id, kind, name, currency, created_at) "
        "VALUES ('kept', 'ASSET', 'Wallet', 'RWF', 'now')",
      );
      first.close();

      final upgraded = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: [...appMigrations, addNotes],
      );
      addTearDown(upgraded.close);

      expect(upgraded.userVersion, appMigrations.length + 1);
      expect(
        upgraded.select("SELECT id FROM ledger_accounts WHERE id = 'kept'"),
        hasLength(1),
      );

      final backupPath = migrationBackupPath(path, appMigrations.length + 1);
      final backup = openAppDatabase(path: backupPath, keyHex: testKey);
      addTearDown(backup.close);
      expect(backup.userVersion, appMigrations.length);
      expect(
        backup.select("SELECT id FROM ledger_accounts WHERE id = 'kept'"),
        hasLength(1),
      );
    });

    test('a failed migration rolls back completely', () {
      openAppDatabase(path: path, keyHex: testKey).close();

      expect(
        () => openAppDatabase(
          path: path,
          keyHex: testKey,
          migrations: [
            ...appMigrations,
            [...addNotes, 'THIS IS NOT SQL'],
          ],
        ),
        throwsA(isA<SqliteException>()),
      );

      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);
      expect(db.userVersion, appMigrations.length);
      expect(
        db.select("SELECT name FROM sqlite_master WHERE name = 'notes'"),
        isEmpty,
      );
    });

    test('refuses a database from a newer app version', () {
      openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: [...appMigrations, addNotes],
      ).close();

      expect(
        () => openAppDatabase(path: path, keyHex: testKey),
        throwsA(isA<DatabaseOpenException>()),
      );
    });
  });
}
