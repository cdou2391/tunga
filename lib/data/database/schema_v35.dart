/// Built-in expense categories for Electricity and Water, unless the person
/// already has an expense category by that name. Utilities becomes Other
/// utilities, keeping everything in it; a name the person gave it stays.
const List<String> schemaV35 = [
  '''
UPDATE ledger_accounts SET name = 'Other utilities'
WHERE id = 'category_account:utilities' AND name = 'Utilities'
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:electricity', 'EXPENSE', 'Electricity', '2026-11-30T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'electricity'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:electricity', id, 'electricity', created_at
FROM ledger_accounts WHERE id = 'category_account:electricity'
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:water', 'EXPENSE', 'Water', '2026-11-30T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'water'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:water', id, 'water', created_at
FROM ledger_accounts WHERE id = 'category_account:water'
''',
];
