import 'package:sqlite3/sqlite3.dart';

/// Columns later migrations add to tables that already had rows, by table,
/// so an upgrade test can compare what was there before.
const Map<String, Set<String>> columnsAddedLater = {
  'goals': {
    'repayment_strategy',
    'extra_repayment_minor',
    'extra_repayment_currency',
  },
  // Version 31: lent loans.
  'loans': {'direction', 'beneficiary_id'},
  // Version 32: place names.
  'merchant_places': {'place_name'},
  // Version 37: bills and subscriptions, and every few months.
  'planned_payments': {'payment_type', 'brand_id', 'amount_is_estimate'},
  'planned_schedules': {'every'},
};

/// Built-in rows later migrations add, by table, as their IDs.
const Map<String, Set<String>> rowsAddedLater = {
  // Version 31: Money lent and Loan repaid to you.
  // Version 35: Electricity and Water.
  // Version 41: Taxes.
  'ledger_accounts': {
    'category_account:loan_lent',
    'category_account:loan_collected',
    'category_account:electricity',
    'category_account:water',
    'category_account:taxes',
  },
  'categories': {
    'category:loan_lent',
    'category:loan_collected',
    'category:electricity',
    'category:water',
    'category:taxes',
  },
};

/// Values later migrations change in built-in rows, by table and ID, with
/// what they were before.
const Map<String, Map<String, Map<String, Object?>>> valuesChangedLater = {
  // Version 35: Utilities becomes Other utilities.
  'ledger_accounts': {
    'category_account:utilities': {'name': 'Utilities'},
  },
};

/// Tables and triggers whose definition later migrations change.
const Set<String> tablesChangedLater = {
  'table goals',
  'table loans',
  'table merchant_places',
  'table planned_payments',
  'table planned_schedules',
  // Version 39: a text's payment can become the transfer it turned out to be.
  'trigger transactions_identity_fixed',
  'trigger entries_recategorize_only',
};

/// Every row of every table, by table, leaving out what later migrations
/// add.
Map<String, String> rowsBeforeLaterMigrations(Database db) => {
  for (final row in db.select(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite%' ORDER BY name",
  ))
    row['name'] as String: [
      for (final found in db.select('SELECT * FROM ${row['name']}'))
        if (!(rowsAddedLater[row['name']]?.contains(found['id']) ?? false))
          {
            for (final MapEntry(:key, :value) in found.entries)
              if (!(columnsAddedLater[row['name']]?.contains(key) ?? false))
                key:
                    valuesChangedLater[row['name']]?[found['id']]?[key] ??
                    value,
          },
    ].toString(),
};
