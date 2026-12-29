import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

/// The version before budgets.
const int _before = 32;

void main() {
  group('budget tables', () {
    late TestDatabase database;
    late Database db;
    const now = '2026-11-26T00:00:00.000Z';

    setUp(() {
      database = TestDatabase();
      db = database.db;
    });

    tearDown(() => database.dispose());

    void budget({
      String id = 'budget:1',
      String name = 'Food',
      int amount = 200000,
      String kind = 'DISCRETIONARY',
      String from = '2026-11',
      String? until,
    }) => db.execute(
      'INSERT INTO budgets (id, name, currency, amount_minor, kind, '
      'from_cycle, until_cycle, created_at, updated_at) '
      "VALUES (?, ?, 'RWF', ?, ?, ?, ?, ?, ?)",
      [id, name, amount, kind, from, until, now, now],
    );

    String expenseCategory() =>
        db
                .select(
                  'SELECT c.id FROM categories c JOIN ledger_accounts a '
                  "ON a.id = c.ledger_account_id WHERE a.kind = 'EXPENSE' LIMIT 1",
                )
                .single['id']
            as String;

    test('hold a budget, its categories, an amount and a plan', () {
      budget();
      final category = expenseCategory();
      db.execute(
        'INSERT INTO budget_categories (budget_id, category_id, from_cycle) '
        "VALUES ('budget:1', ?, '2026-11')",
        [category],
      );
      db.execute(
        'INSERT INTO budget_cycle_amounts (budget_id, cycle, amount_minor, '
        "updated_at) VALUES ('budget:1', '2026-12', 250000, ?)",
        [now],
      );

      expect(
        db.select('SELECT kind FROM budgets').single['kind'],
        'DISCRETIONARY',
      );
      expect(db.select('SELECT * FROM budget_categories'), hasLength(1));
      expect(db.select('SELECT * FROM budget_cycle_amounts'), hasLength(1));
    });

    test('refuse what a budget can never be', () {
      expect(() => budget(name: '  '), throwsA(isA<SqliteException>()));
      expect(() => budget(amount: -1), throwsA(isA<SqliteException>()));
      expect(() => budget(kind: 'FUN'), throwsA(isA<SqliteException>()));
      expect(() => budget(from: 'Nov 2026'), throwsA(isA<SqliteException>()));
      expect(
        () => budget(from: '2026-11', until: '2026-11'),
        throwsA(isA<SqliteException>()),
      );
      expect(
        () => db.execute(
          'INSERT INTO budget_categories (budget_id, category_id, from_cycle) '
          "VALUES ('budget:missing', ?, '2026-11')",
          [expenseCategory()],
        ),
        throwsA(isA<SqliteException>()),
      );
    });

    test('include a planned payment in one budget only', () {
      budget();
      budget(id: 'budget:2', name: 'Household');
      final ledger = Ledger(db);
      final plan = ledger.plans.add(
        title: 'Rent',
        amountMinor: 150000,
        firstDueOn: DateTime(2026, 12, 1),
      );
      db.execute(
        'INSERT INTO budget_plan_links (plan_id, budget_id, created_at) '
        "VALUES (?, 'budget:1', ?)",
        [plan, now],
      );

      expect(
        () => db.execute(
          'INSERT INTO budget_plan_links (plan_id, budget_id, created_at) '
          "VALUES (?, 'budget:2', ?)",
          [plan, now],
        ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('upgrading to budgets', () {
    late Directory directory;
    late String path;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('tunga_budgets_');
      path = p.join(directory.path, 'tunga.db');
    });

    tearDown(() => directory.deleteSync(recursive: true));

    Database open({int? version}) => openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: version == null
          ? appMigrations
          : appMigrations.take(version).toList(),
    );

    test('keeps every row, and starts with no budgets', () {
      final old = open(version: _before);
      final ledger = Ledger(old);
      final wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        openingBalanceMinor: 100000,
      );
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 2500,
        idempotencyKey: 'pay:1',
      );
      final before = {
        for (final row in old.select(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite%'",
        ))
          row['name'] as String: old
              .select('SELECT * FROM ${row['name']}')
              .toString(),
      };
      old.close();

      final upgraded = open();

      expect(
        upgraded.select('PRAGMA user_version').single.values.single,
        appMigrations.length,
      );
      // Version 35 renames Utilities and adds Electricity and Water, and
      // version 41 adds Taxes; with that put back, every row is as it was.
      upgraded
        ..execute(
          "UPDATE ledger_accounts SET name = 'Utilities' "
          "WHERE id = 'category_account:utilities'",
        )
        ..execute(
          "DELETE FROM categories WHERE id IN ('category:electricity', "
          "'category:water', 'category:taxes')",
        )
        ..execute(
          'DELETE FROM ledger_accounts WHERE id IN '
          "('category_account:electricity', 'category_account:water', "
          "'category_account:taxes')",
        );
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(
          upgraded.select('SELECT * FROM $table').toString(),
          rows,
          reason: table,
        );
      }
      for (final table in [
        'budgets',
        'budget_categories',
        'budget_cycle_amounts',
        'budget_plan_links',
      ]) {
        expect(upgraded.select('SELECT * FROM $table'), isEmpty, reason: table);
      }
      upgraded.close();
    });
  });
}
