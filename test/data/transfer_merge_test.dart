import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String bank;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 50000,
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 50000,
    );
  });
  tearDown(() => database.dispose());

  String paidFromWallet({bool needsReview = true, String key = 'message:1'}) =>
      ledger.recordFromMessage(
        fromAccountId: wallet,
        amountMinor: 1000,
        feeAccountId: wallet,
        feeMinor: 20,
        idempotencyKey: key,
        needsReview: needsReview,
      );

  bool merge(String id, {int amount = 1000, bool isOutgoing = false}) =>
      ledger.mergeIntoTransfer(
        transactionId: id,
        accountId: bank,
        isOutgoing: isOutgoing,
        amountMinor: amount,
      );

  test('a text\'s payment waiting for review becomes the transfer', () {
    final id = paidFromWallet();

    expect(merge(id), isTrue);

    expect(ledger.activityItem(id).type, TransactionType.transfer);
    expect(ledger.balanceOf(wallet), 50000 - 1020);
    expect(ledger.balanceOf(bank), 51000);
    expect(ledger.activityItem(id).needsReview, isTrue);
    expect(ledger.integrityProblems(), isEmpty);
    final audit = database.db.select(
      'SELECT field FROM audit_log WHERE entity_id = ?',
      [id],
    );
    expect([
      for (final row in audit) row['field'],
    ], containsAll(['type', 'account']));
  });

  test('anything else is left as it is', () {
    final reviewed = paidFromWallet(needsReview: false, key: 'message:2');
    final review = paidFromWallet(key: 'message:3');

    expect(merge(reviewed), isFalse, reason: 'already reviewed');
    expect(merge(review, amount: 999), isFalse, reason: 'another amount');
    expect(merge(review, isOutgoing: true), isFalse, reason: 'the wrong way');
    expect(ledger.activityItem(reviewed).type, TransactionType.payment);
    expect(ledger.activityItem(review).type, TransactionType.payment);
  });

  test('the database still refuses any other change', () {
    final reviewed = paidFromWallet(needsReview: false, key: 'message:4');
    final review = paidFromWallet(key: 'message:5');
    final db = database.db;

    expect(
      () => db.execute(
        "UPDATE transactions SET type = 'TRANSFER' WHERE id = ?",
        [reviewed],
      ),
      throwsA(isA<SqliteException>()),
    );
    expect(
      () => db.execute("UPDATE transactions SET type = 'INCOME' WHERE id = ?", [
        review,
      ]),
      throwsA(isA<SqliteException>()),
    );
    // A category side can't move to an account while it's still a payment.
    expect(
      () => db.execute(
        'UPDATE ledger_entries SET ledger_account_id = ? '
        "WHERE transaction_id = ? AND ledger_account_id <> ? AND line = 'PRINCIPAL'",
        [bank, review, wallet],
      ),
      throwsA(isA<SqliteException>()),
    );
    expect(
      () => db.execute(
        'UPDATE ledger_entries SET amount_minor = 5 WHERE transaction_id = ?',
        [review],
      ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('version 39 keeps what was there', () {
    final directory = Directory.systemTemp.createTempSync('tunga_merge_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = p.join(directory.path, 'old.db');
    var db = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: appMigrations.take(38).toList(),
    );
    final old = Ledger(db);
    final account = old.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 7000,
    );
    db.close();

    db = openAppDatabase(path: path, keyHex: testKey);
    addTearDown(db.close);

    expect(db.userVersion, appMigrations.length);
    expect(Ledger(db).balanceOf(account), 7000);
  });
}
