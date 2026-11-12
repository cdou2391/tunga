/// Accounts that texts arriving since were about, which Ranga doesn't track,
/// such as `bk:6359`: each one's currency, how its balance has followed on
/// from text to text, and the latest balance given.
const List<String> schemaV17 = [
  '''
CREATE TABLE account_alerts (
  account_key   TEXT PRIMARY KEY,
  currency      TEXT NOT NULL,
  texts         INTEGER NOT NULL,
  follows       INTEGER NOT NULL,
  running_minor INTEGER,
  balance_minor INTEGER,
  as_of         TEXT,
  first_seen    TEXT NOT NULL
)
''',
];
