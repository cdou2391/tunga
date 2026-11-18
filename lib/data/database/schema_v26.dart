/// Food and groceries splits in two. The built-in category becomes Groceries,
/// with a cart for its icon, keeping everything already in it. Fast food and
/// restaurants is new, unless the person already has an expense category by
/// that name. A name or icon the person changed is left as they set it.
const List<String> schemaV26 = [
  '''
UPDATE ledger_accounts SET name = 'Groceries'
WHERE id = 'category_account:food' AND name = 'Food and groceries'
''',
  '''
UPDATE categories SET icon_key = 'groceries'
WHERE id = 'category:food' AND icon_key = 'food'
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:restaurants', 'EXPENSE', 'Fast food and restaurants',
       '2026-11-18T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE'
    AND lower(trim(a.name)) = 'fast food and restaurants'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:restaurants', id, 'food', created_at
FROM ledger_accounts WHERE id = 'category_account:restaurants'
''',
];
