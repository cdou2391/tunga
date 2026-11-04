/// Default categories, so a person can categorize their first transaction
/// without setting anything up. Their IDs are fixed, so they are the same on
/// every device.
const List<String> schemaV4 = [
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at) VALUES
  ('category_account:salary',        'INCOME',  'Salary',               '2026-11-05T00:00:00.000Z'),
  ('category_account:business',      'INCOME',  'Business',             '2026-11-05T00:00:00.000Z'),
  ('category_account:gift_received', 'INCOME',  'Gift received',        '2026-11-05T00:00:00.000Z'),
  ('category_account:food',          'EXPENSE', 'Food and groceries',   '2026-11-05T00:00:00.000Z'),
  ('category_account:housing',       'EXPENSE', 'Rent and housing',     '2026-11-05T00:00:00.000Z'),
  ('category_account:transport',     'EXPENSE', 'Transport',            '2026-11-05T00:00:00.000Z'),
  ('category_account:utilities',     'EXPENSE', 'Utilities',            '2026-11-05T00:00:00.000Z'),
  ('category_account:airtime',       'EXPENSE', 'Airtime and internet', '2026-11-05T00:00:00.000Z'),
  ('category_account:health',        'EXPENSE', 'Health',               '2026-11-05T00:00:00.000Z'),
  ('category_account:education',     'EXPENSE', 'Education',            '2026-11-05T00:00:00.000Z'),
  ('category_account:family',        'EXPENSE', 'Family support',       '2026-11-05T00:00:00.000Z'),
  ('category_account:shopping',      'EXPENSE', 'Shopping',             '2026-11-05T00:00:00.000Z'),
  ('category_account:entertainment', 'EXPENSE', 'Entertainment',        '2026-11-05T00:00:00.000Z')
''',
  '''
INSERT INTO categories (id, ledger_account_id, updated_at)
SELECT replace(id, 'category_account:', 'category:'), id, created_at
FROM ledger_accounts
WHERE id LIKE 'category\\_account:%' ESCAPE '\\'
''',
];
