/// Loans received by text, such as a MoMo loan payout. The text stays as it
/// was recorded, moved to the built-in Loan received income category; a linked
/// posting against "Loan principal repaid" puts the amount on the loan, so net
/// worth stays right. A payout the person says isn't a loan isn't offered again.
const List<String> schemaV23 = [
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:loan_received', 'INCOME', 'Loan received',
       '2026-11-14T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'INCOME' AND lower(trim(a.name)) = 'loan received'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:loan_received', id, 'loan', created_at
FROM ledger_accounts WHERE id = 'category_account:loan_received'
''',
  '''
CREATE TABLE loan_payouts (
  transaction_id           TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  loan_id                  TEXT NOT NULL REFERENCES loans(id),
  principal_transaction_id TEXT NOT NULL REFERENCES transactions(id),
  created_at               TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE loan_payouts_dismissed (
  transaction_id TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id)
) STRICT
''',
];
