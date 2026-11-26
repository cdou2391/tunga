import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/schema_v1.dart';
import 'package:tunga/data/database/schema_v2.dart';
import 'package:tunga/data/database/schema_v3.dart';
import 'package:tunga/data/database/schema_v4.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/ledger/reference.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/legacy_data.dart';
import '../support/test_database.dart';

void main() {
  final pattern = RegExp(r'^RNG-[A-HJ-NP-Z2-9]{8}$');

  test('a new reference is readable and leaves out confusing characters', () {
    for (var i = 0; i < 200; i++) {
      expect(newReference(), matches(pattern));
    }
  });

  group('every transaction', () {
    late TestDatabase database;
    late Ledger ledger;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
    });

    tearDown(() => database.dispose());

    test('gets its own reference, however it was recorded', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100000,
      );
      final bank = ledger.createAccount(
        name: 'Bank',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 100000,
      );
      final expense = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'expense',
      );
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'income',
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 100,
        feeMinor: 10,
        counterpartyName: 'Annette',
        idempotencyKey: 'payment',
      );
      ledger.recordTransfer(
        fromAccountId: wallet,
        toAccountId: bank,
        amountMinor: 100,
        idempotencyKey: 'transfer',
      );
      ledger.reverse(transactionId: expense, idempotencyKey: 'reversal');

      final references = [
        for (final item in ledger.activities()) item.reference,
      ];
      expect(references, hasLength(7));
      expect(references.toSet(), hasLength(7));
      expect(references, everyElement(matches(pattern)));
    });

    test('a repeated tap keeps the same reference', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 1000,
      );
      String expense() => ledger.recordExpense(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'same',
      );
      final first = ledger.activityItem(expense()).reference;

      expect(ledger.activityItem(expense()).reference, first);
    });

    test('a clash is replaced with a new reference', () {
      final codes = ['RNG-AAAAAAAA', 'RNG-AAAAAAAA', 'RNG-BBBBBBBB'].iterator;
      final clashing = Ledger(
        database.db,
        makeReference: () {
          codes.moveNext();
          return codes.current;
        },
      );
      final first = clashing.createAccount(
        name: 'One',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100,
      );
      final second = clashing.createAccount(
        name: 'Two',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100,
      );

      expect(
        ledger.activities(accountId: first).single.reference,
        'RNG-AAAAAAAA',
      );
      expect(
        ledger.activities(accountId: second).single.reference,
        'RNG-BBBBBBBB',
      );
    });

    test('search finds it, whatever the case', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 1000,
      );
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'expense',
      );
      final reference = ledger.activityItem(id).reference;

      final found = ledger.activities(search: reference.toLowerCase());

      expect(found.single.id, id);
    });

    test('the database rejects changing or removing it', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 1000,
      );
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'expense',
      );

      for (final value in ['RNG-CHANGED1', null]) {
        expect(
          () => database.db.execute(
            'UPDATE transactions SET reference = ? WHERE id = ?',
            [value, id],
          ),
          throwsA(isA<SqliteException>()),
        );
      }
    });
  });

  test('upgrading gives existing transactions unique references', () {
    final directory = Directory.systemTemp.createTempSync('tunga_reference_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = p.join(directory.path, 'test.db');
    final old = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: const [schemaV1, schemaV2, schemaV3, schemaV4],
    );
    final wallet = legacyAccount(
      old,
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 100000,
      fundingProvider: 'MTN MoMo',
    );
    for (var i = 0; i < 50; i++) {
      legacyTransaction(
        old,
        type: 'EXPENSE',
        from: wallet,
        to: 'system:uncategorized_expense',
        amountMinor: 100,
      );
    }
    old.close();

    final db = openAppDatabase(path: path, keyHex: testKey);
    addTearDown(db.close);
    final ledger = Ledger(db);

    final references = [for (final item in ledger.activities()) item.reference];
    expect(references, hasLength(51));
    expect(references.toSet(), hasLength(51));
    expect(references, everyElement(matches(pattern)));
    expect(ledger.balanceOf(wallet), 95000);
    expect(ledger.integrityProblems(), isEmpty);
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(db.select('SELECT * FROM payment_intents'), isEmpty);
  });
}
