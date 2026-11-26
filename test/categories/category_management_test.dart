import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/categories/category_icons.dart';
import 'package:tunga/categories/category_keys.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  const expense = LedgerAccountKind.expense;
  const income = LedgerAccountKind.income;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });
  tearDown(() {
    expect(ledger.integrityProblems(), isEmpty);
    database.dispose();
  });

  Matcher error(LedgerErrorCode code) =>
      throwsA(isA<LedgerException>().having((e) => e.code, 'code', code));

  test('icon collection and validation use the same stable keys', () {
    expect(categoryIcons.keys.toSet(), categoryIconKeys);
    for (final kind in [income, expense]) {
      for (final c in ledger.categories(kind)) {
        expect(c.iconKey, defaultCategoryIconKey(c.id));
      }
    }
  });

  test('creates and persists trimmed names, kind and icon', () {
    final id = ledger.createCategory(
      name: '  Holidays  ',
      kind: expense,
      iconKey: 'travel',
    );
    database.reopen();
    ledger = Ledger(database.db);
    final c = ledger.category(id);
    expect(c.name, 'Holidays');
    expect(c.kind, expense);
    expect(c.iconKey, 'travel');
    expect(c.isArchived, isFalse);
    expect(ledger.categories(income).map((c) => c.id), isNot(contains(id)));
  });

  test('rejects blank, duplicate and invalid input without partial writes', () {
    final count = database.db.select('SELECT * FROM ledger_accounts').length;
    expect(
      () => ledger.createCategory(name: '  ', kind: expense),
      error(LedgerErrorCode.invalidName),
    );
    expect(
      () => ledger.createCategory(name: ' transport ', kind: expense),
      error(LedgerErrorCode.duplicateCategoryName),
    );
    expect(
      () => ledger.createCategory(
        name: 'Trips',
        kind: expense,
        iconKey: 'unknown',
      ),
      error(LedgerErrorCode.invalidCategoryIcon),
    );
    expect(
      () => ledger.createCategory(name: 'Trips', kind: LedgerAccountKind.asset),
      error(LedgerErrorCode.categoryKindMismatch),
    );
    expect(database.db.select('SELECT * FROM ledger_accounts').length, count);
    ledger.createCategory(name: 'Transport', kind: income);
  });

  test('renaming and archiving retain postings, corrections and balances', () {
    final wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 100000,
    );
    final id = ledger.recordExpense(
      accountId: wallet,
      amountMinor: 5000,
      categoryId: 'category:food',
      idempotencyKey: 'purchase',
    );
    final entries = database.db
        .select('SELECT * FROM ledger_entries')
        .map((r) => Map<String, Object?>.from(r))
        .toList();
    ledger.updateCategory(
      categoryId: 'category:food',
      name: 'Market food',
      iconKey: 'shopping',
    );
    ledger.archiveCategory('category:food');
    expect(ledger.balanceOf(wallet), 95000);
    expect(ledger.activityItem(id).categoryName, 'Market food');
    expect(ledger.activityItem(id).categoryIconKey, 'shopping');
    expect(
      database.db
          .select('SELECT * FROM ledger_entries')
          .map((r) => Map<String, Object?>.from(r))
          .toList(),
      entries,
    );
    expect(
      ledger.categories(expense).map((c) => c.id),
      isNot(contains('category:food')),
    );
    expect(
      () => ledger.recordExpense(
        accountId: wallet,
        amountMinor: 100,
        categoryId: 'category:food',
        idempotencyKey: 'archived',
      ),
      error(LedgerErrorCode.categoryArchived),
    );
    expect(
      () =>
          ledger.changeCategory(transactionId: id, categoryId: 'category:food'),
      error(LedgerErrorCode.categoryArchived),
    );
    ledger.reverse(transactionId: id, idempotencyKey: 'reverse');
    expect(ledger.balanceOf(wallet), 100000);
    ledger.restoreCategory('category:food');
    expect(
      ledger.categories(expense).map((c) => c.id),
      contains('category:food'),
    );
    final audit = database.db
        .select(
          "SELECT field FROM audit_log WHERE entity_type = 'category' AND entity_id = ?",
          ['category:food'],
        )
        .map((r) => r['field']);
    expect(audit, containsAll(['name', 'icon_key', 'archived_at']));
  });

  test('archive survives restart and reserves the name for restoration', () {
    ledger.archiveCategory('category:transport');
    database.reopen();
    ledger = Ledger(database.db);
    expect(ledger.category('category:transport').isArchived, isTrue);
    expect(
      () => ledger.createCategory(name: 'TRANSPORT', kind: expense),
      error(LedgerErrorCode.duplicateCategoryName),
    );
    expect(
      () => ledger.updateCategory(
        categoryId: 'category:food',
        name: 'Transport',
        iconKey: 'food',
      ),
      error(LedgerErrorCode.duplicateCategoryName),
    );
    expect(ledger.category('category:food').name, 'Groceries');
    ledger.restoreCategory('category:transport');
    expect(ledger.category('category:transport').isArchived, isFalse);
  });

  test('system fallbacks and fees cannot be renamed or archived', () {
    for (final id in [
      'category:uncategorized_expense',
      'category:uncategorized_income',
      'category:fees',
    ]) {
      expect(
        () => ledger.archiveCategory(id),
        error(LedgerErrorCode.protectedCategory),
      );
      expect(
        () => ledger.updateCategory(
          categoryId: id,
          name: 'Changed',
          iconKey: 'food',
        ),
        error(LedgerErrorCode.protectedCategory),
      );
    }
    expect(
      () => ledger.restoreCategory('missing'),
      error(LedgerErrorCode.categoryNotFound),
    );
  });

  test(
    'v8 upgrade preserves categories, transactions and encrypted backup',
    () {
      final directory = Directory.systemTemp.createTempSync(
        'tunga_category_upgrade_',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final path = '${directory.path}/upgrade.db';
      final old = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: appMigrations.take(8).toList(),
      );
      final oldLedger = Ledger(old);
      final wallet = oldLedger.createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 5000,
      );
      final transaction = oldLedger.recordExpense(
        accountId: wallet,
        amountMinor: 1000,
        categoryId: 'category:food',
        idempotencyKey: 'legacy',
      );
      old.execute(
        "INSERT INTO ledger_accounts (id,kind,name,created_at) VALUES "
        "('custom_account','EXPENSE','Custom','now')",
      );
      old.execute(
        "INSERT INTO categories (id,ledger_account_id,updated_at,archived_at) "
        "VALUES ('custom','custom_account','now','2026-11-01T00:00:00.000Z')",
      );
      old.close();
      final upgraded = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(upgraded.close);
      final upgradedLedger = Ledger(upgraded);
      expect(upgradedLedger.balanceOf(wallet), 4000);
      // Food and groceries became Groceries, with a cart, in the latest step.
      expect(
        upgradedLedger.activityItem(transaction).categoryIconKey,
        'groceries',
      );
      expect(upgradedLedger.category('category:gift_received').iconKey, 'gift');
      expect(upgradedLedger.category('custom').iconKey, 'category');
      expect(upgradedLedger.category('custom').isArchived, isTrue);
      final backup = openAppDatabase(
        path: migrationBackupPath(path, appMigrations.length),
        keyHex: testKey,
        migrations: appMigrations.take(8).toList(),
      );
      addTearDown(backup.close);
      expect(backup.userVersion, 8);
      expect(Ledger(backup).balanceOf(wallet), 4000);
      expect(upgraded.select('PRAGMA foreign_key_check'), isEmpty);
    },
  );
}
