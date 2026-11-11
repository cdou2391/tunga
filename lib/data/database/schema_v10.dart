/// A credit card can keep its limit, so what's left to spend can be shown.
const List<String> schemaV10 = [
  '''
ALTER TABLE tracked_accounts ADD COLUMN credit_limit_minor INTEGER
  CHECK (credit_limit_minor IS NULL OR credit_limit_minor > 0)
''',
];
