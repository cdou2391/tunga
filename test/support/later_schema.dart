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
};

/// Built-in rows later migrations add, by table, as their IDs.
const Map<String, Set<String>> rowsAddedLater = {
  // Version 31: Money lent and Loan repaid to you.
  'ledger_accounts': {
    'category_account:loan_lent',
    'category_account:loan_collected',
  },
  'categories': {'category:loan_lent', 'category:loan_collected'},
};

/// Tables whose definition later migrations change.
const Set<String> tablesChangedLater = {
  'table goals',
  'table loans',
  'table merchant_places',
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
                key: value,
          },
    ].toString(),
};
