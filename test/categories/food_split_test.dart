import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/categories/category_keys.dart';
import 'package:tunga/data/database/schema_v26.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  /// The database as it was before the split: one Food and groceries
  /// category, with the name and icon given.
  void beforeSplit({String name = 'Food and groceries', String icon = 'food'}) {
    database.db.execute(
      "DELETE FROM categories WHERE id = 'category:restaurants'",
    );
    database.db.execute(
      "DELETE FROM ledger_accounts WHERE id = 'category_account:restaurants'",
    );
    database.db.execute(
      "UPDATE ledger_accounts SET name = ? WHERE id = 'category_account:food'",
      [name],
    );
    database.db.execute(
      "UPDATE categories SET icon_key = ? WHERE id = 'category:food'",
      [icon],
    );
  }

  void split() {
    for (final statement in schemaV26) {
      database.db.execute(statement);
    }
  }

  Map<String, String> expenseCategories() => {
    for (final category in ledger.categories(LedgerAccountKind.expense))
      category.id: category.name,
  };

  test('a new install has Groceries and Fast food and restaurants', () {
    final categories = expenseCategories();
    expect(categories['category:food'], 'Groceries');
    expect(categories['category:restaurants'], 'Fast food and restaurants');
    expect(categories.values, isNot(contains('Food and groceries')));
    expect(ledger.category('category:food').iconKey, 'groceries');
    expect(ledger.category('category:restaurants').iconKey, 'food');
    expect(defaultCategoryIconKey('category:food'), 'groceries');
    expect(defaultCategoryIconKey('category:restaurants'), 'food');
  });

  test('what was in Food and groceries is in Groceries', () {
    beforeSplit();
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 100000,
    );
    // Made-up purchase.
    final id = ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 12500,
      categoryId: 'category:food',
      idempotencyKey: 'market',
    );
    expect(ledger.activityItem(id).categoryName, 'Food and groceries');

    split();

    expect(ledger.activityItem(id).categoryName, 'Groceries');
    expect(ledger.category('category:food').iconKey, 'groceries');
    expect(
      expenseCategories()['category:restaurants'],
      'Fast food and restaurants',
    );
  });

  test('a name and icon the person chose are kept', () {
    beforeSplit(name: 'Food', icon: 'shopping');

    split();

    expect(ledger.category('category:food').name, 'Food');
    expect(ledger.category('category:food').iconKey, 'shopping');
  });

  test('a category the person already made by that name isn\'t doubled', () {
    beforeSplit();
    ledger.createCategory(
      name: 'Fast food and restaurants',
      kind: LedgerAccountKind.expense,
      iconKey: 'food',
    );

    split();

    expect(
      expenseCategories().values.where(
        (name) => name == 'Fast food and restaurants',
      ),
      hasLength(1),
    );
  });
}
