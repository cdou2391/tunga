/// A transfer between currencies that a provider's message gave only one side
/// of. The other side, worked out from a published rate, is an estimate until
/// that account's own message gives the real amount.
const List<String> schemaV12 = [
  '''
CREATE TABLE message_estimates (
  transaction_id TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  account_id     TEXT NOT NULL,
  created_at     TEXT NOT NULL,
  resolved_at    TEXT
)
''',
];
