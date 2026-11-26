/// Loans the person made to someone else, beside those they took. A lent
/// loan's own ledger account is an asset: what's left for the borrower to
/// repay counts in net worth. Existing loans stay borrowed.
///
/// Lending and being repaid have categories of their own, Money lent and Loan
/// repaid to you, so neither counts as spending or income. A payment already
/// recorded, such as from a text, can become money lent: it moves to Money
/// lent, and a linked posting against "Loan principal repaid" puts it on the
/// loan. Repayments use `loan_repayments`, as borrowed loans' do. Money
/// received that looks like a borrower repaying is offered, never linked by
/// itself; one turned down for a loan isn't offered for it again.
const List<String> schemaV31 = [
  '''
ALTER TABLE loans ADD COLUMN direction TEXT NOT NULL DEFAULT 'BORROWED'
  CHECK (direction IN ('BORROWED', 'LENT'))
''',
  'ALTER TABLE loans ADD COLUMN beneficiary_id TEXT REFERENCES beneficiaries(id)',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:loan_lent', 'EXPENSE', 'Money lent',
       '2026-11-26T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'money lent'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:loan_lent', id, 'loan', created_at
FROM ledger_accounts WHERE id = 'category_account:loan_lent'
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:loan_collected', 'INCOME', 'Loan repaid to you',
       '2026-11-26T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'INCOME' AND lower(trim(a.name)) = 'loan repaid to you'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:loan_collected', id, 'loan', created_at
FROM ledger_accounts WHERE id = 'category_account:loan_collected'
''',
  '''
CREATE TABLE loan_lendings (
  transaction_id           TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  loan_id                  TEXT NOT NULL REFERENCES loans(id),
  principal_transaction_id TEXT NOT NULL REFERENCES transactions(id),
  created_at               TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_loan_lendings_loan ON loan_lendings (loan_id)',
  '''
CREATE TABLE loan_collections_dismissed (
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  loan_id        TEXT NOT NULL REFERENCES loans(id),
  PRIMARY KEY (transaction_id, loan_id)
) STRICT
''',
];
