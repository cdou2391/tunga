/// Importing past provider texts: the accounts whose history was moved back to
/// start from their texts, and each import that ran.
const List<String> schemaV13 = [
  '''
CREATE TABLE sms_history_accounts (
  account_id   TEXT NOT NULL PRIMARY KEY,
  history_from TEXT NOT NULL,
  created_at   TEXT NOT NULL
)
''',
  '''
CREATE TABLE sms_imports (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  finished_at TEXT NOT NULL,
  texts       INTEGER NOT NULL,
  recorded    INTEGER NOT NULL,
  already     INTEGER NOT NULL,
  not_read    INTEGER NOT NULL
)
''',
];
