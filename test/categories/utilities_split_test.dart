import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

/// The version before Electricity and Water.
const int _before = 34;

void main() {
  late Directory directory;
  late String path;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tunga_utilities_');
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

  List<String> expenseNames(Ledger ledger) => [
    for (final category in ledger.categories(LedgerAccountKind.expense))
      category.name,
  ];

  test('Utilities becomes Other utilities, keeping what was in it', () {
    final old = open(version: _before);
    final ledger = Ledger(old);
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 100000,
    );
    final paid = ledger.recordExpense(
      accountId: wallet,
      amountMinor: 5000,
      categoryId: 'category:utilities',
      idempotencyKey: 'bill',
    );
    old.close();

    final upgraded = open();
    addTearDown(upgraded.close);
    final after = Ledger(upgraded);

    expect(after.category('category:utilities').name, 'Other utilities');
    expect(
      after.activities().singleWhere((a) => a.id == paid).categoryName,
      'Other utilities',
    );
    expect(after.category('category:electricity').name, 'Electricity');
    expect(after.category('category:electricity').iconKey, 'electricity');
    expect(after.category('category:water').name, 'Water');
    expect(after.category('category:water').iconKey, 'water');
  });

  test('a name the person gave it, or a Water of their own, is kept', () {
    final old = open(version: _before);
    final ledger = Ledger(old);
    ledger.updateCategory(
      categoryId: 'category:utilities',
      name: 'House bills',
      iconKey: 'utilities',
    );
    ledger.createCategory(name: 'water', kind: LedgerAccountKind.expense);
    old.close();

    final upgraded = open();
    addTearDown(upgraded.close);
    final names = expenseNames(Ledger(upgraded));

    expect(names, contains('House bills'));
    expect(names, isNot(contains('Other utilities')));
    expect(names.where((name) => name.toLowerCase() == 'water'), ['water']);
    expect(names, contains('Electricity'));
  });
}
