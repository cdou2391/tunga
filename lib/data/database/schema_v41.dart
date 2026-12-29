/// A built-in expense category for Taxes, paid to Rwanda Revenue, unless the
/// person already has an expense category by that name.
const List<String> schemaV41 = [
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:taxes', 'EXPENSE', 'Taxes', '2026-12-29T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'taxes'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:taxes', id, 'taxes', created_at
FROM ledger_accounts WHERE id = 'category_account:taxes'
''',
];
