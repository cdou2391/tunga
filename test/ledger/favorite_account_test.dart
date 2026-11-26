import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/data/database/schema_v1.dart';
import 'package:tunga/data/database/schema_v2.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/legacy_data.dart';
import '../support/test_database.dart';

void main() {
  group('the favorite account', () {
    late TestDatabase database;
    late Ledger ledger;
    late String first;
    late String second;

    Matcher ledgerError(LedgerErrorCode code) => throwsA(
      isA<LedgerException>().having((error) => error.code, 'code', code),
    );

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
      first = ledger.createAccount(
        name: 'First',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 100,
      );
      second = ledger.createAccount(
        name: 'Second',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 200,
      );
    });

    tearDown(() => database.dispose());

    test('no account is the favorite to begin with', () {
      expect(ledger.accounts().where((account) => account.isFavorite), isEmpty);
    });

    test('there is only ever one', () {
      ledger.setFavorite(first);
      ledger.setFavorite(second);

      expect(ledger.account(first).isFavorite, isFalse);
      expect(ledger.account(second).isFavorite, isTrue);
    });

    test('the database refuses a second favorite', () {
      ledger.setFavorite(first);

      expect(
        () => database.db.execute(
          'UPDATE tracked_accounts SET is_favorite = 1 '
          'WHERE ledger_account_id = ?',
          [second],
        ),
        throwsA(isA<SqliteException>()),
      );
    });

    test('can be removed', () {
      ledger.setFavorite(first);
      ledger.clearFavorite(first);

      expect(ledger.account(first).isFavorite, isFalse);
    });

    test('setting it again changes nothing', () {
      ledger.setFavorite(first);
      ledger.setFavorite(first);

      expect(ledger.account(first).isFavorite, isTrue);
      expect(
        database.db.select(
          "SELECT id FROM audit_log WHERE field = 'is_favorite'",
        ),
        hasLength(1),
      );
    });

    test('changes no balance', () {
      ledger.setFavorite(first);

      expect(ledger.balanceOf(first), 100);
      expect(ledger.netWorth(), {'RWF': 300});
    });

    test('a credit card can\'t be the favorite', () {
      final card = ledger.createAccount(
        name: 'Card',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 100,
      );

      expect(
        () => ledger.setFavorite(card),
        ledgerError(LedgerErrorCode.cannotBeFavorite),
      );
    });

    test('an archived account can\'t be the favorite', () {
      ledger.archiveAccount(first);

      expect(
        () => ledger.setFavorite(first),
        ledgerError(LedgerErrorCode.cannotBeFavorite),
      );
    });

    test('archiving it clears the favorite, and unarchiving doesn\'t restore '
        'it', () {
      ledger.setFavorite(first);

      ledger.archiveAccount(first);
      expect(ledger.account(first).isFavorite, isFalse);

      ledger.unarchiveAccount(first);
      expect(ledger.account(first).isFavorite, isFalse);
    });

    test('archiving a different account keeps the favorite', () {
      ledger.setFavorite(first);

      ledger.archiveAccount(second);

      expect(ledger.account(first).isFavorite, isTrue);
    });
  });

  test('upgrading keeps accounts, with no favorite chosen', () {
    final directory = Directory.systemTemp.createTempSync('tunga_favorite_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = p.join(directory.path, 'test.db');

    final old = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: const [schemaV1, schemaV2],
    );
    final id = legacyAccount(
      old,
      name: 'Kept',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 500,
    );
    old.close();

    final db = openAppDatabase(path: path, keyHex: testKey);
    addTearDown(db.close);
    final ledger = Ledger(db);

    expect(db.userVersion, appMigrations.length);
    expect(ledger.account(id).balanceMinor, 500);
    expect(ledger.account(id).isFavorite, isFalse);

    ledger.setFavorite(id);
    expect(ledger.account(id).isFavorite, isTrue);
  });
}
