/// Transactions recorded from a provider's message that matched none of the
/// person's payments wait here until they say whether it's theirs, as a
/// message can be faked.
const List<String> schemaV11 = [
  '''
CREATE TABLE message_reviews (
  transaction_id TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  flagged_at     TEXT NOT NULL
)
''',
];
