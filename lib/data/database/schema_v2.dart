/// Widens the account types a tracked account can have.
///
/// SQLite can't change a CHECK constraint in place, so the table is rebuilt.
/// Foreign keys are off while migrations run, and are checked before commit.
const List<String> schemaV2 = [
  '''
CREATE TABLE tracked_accounts_new (
  ledger_account_id TEXT NOT NULL PRIMARY KEY REFERENCES ledger_accounts(id),
  account_type      TEXT NOT NULL CHECK (account_type IN ('BANK','SAVINGS',
                      'CASH','MOBILE_WALLET','CREDIT_CARD','PREPAID_CARD',
                      'INVESTMENT','OTHER')),
  institution       TEXT,
  masked_identifier TEXT,
  color             TEXT,
  icon              TEXT,
  sort_order        INTEGER,
  archived_at       TEXT,
  updated_at        TEXT NOT NULL
) STRICT
''',
  '''
INSERT INTO tracked_accounts_new (ledger_account_id, account_type, institution,
  masked_identifier, color, icon, sort_order, archived_at, updated_at)
SELECT ledger_account_id, account_type, institution, masked_identifier, color,
  icon, sort_order, archived_at, updated_at
FROM tracked_accounts
''',
  'DROP TABLE tracked_accounts',
  'ALTER TABLE tracked_accounts_new RENAME TO tracked_accounts',
];
