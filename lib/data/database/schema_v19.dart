/// Loans, each with a ledger account of its own that only it uses, so what's
/// left to repay comes from the ledger. Repayments are ordinary payments,
/// categorised Loan repayment so they count as spending in full; the principal
/// part of each is moved off the loan by a linked posting against "Loan
/// principal repaid", so net worth stays right.
const List<String> schemaV19 = [
  '''
INSERT INTO ledger_accounts (id, kind, name, currency, system_key, created_at)
VALUES ('system:loan_principal', 'EQUITY', 'Loan principal repaid', NULL,
        'loan_principal', '2026-11-14T00:00:00.000Z')
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:loan_repayment', 'EXPENSE', 'Loan repayment',
       '2026-11-14T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'loan repayment'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:loan_repayment', id, 'loan', created_at
FROM ledger_accounts WHERE id = 'category_account:loan_repayment'
''',
  '''
CREATE TABLE loans (
  id                       TEXT NOT NULL PRIMARY KEY,
  name                     TEXT NOT NULL,
  lender                   TEXT NOT NULL,
  currency                 TEXT NOT NULL,
  ledger_account_id        TEXT NOT NULL UNIQUE REFERENCES ledger_accounts(id),
  original_principal_minor INTEGER CHECK (original_principal_minor > 0),
  started_on               TEXT,
  rate                     TEXT,
  maturity_on              TEXT,
  installment_minor        INTEGER CHECK (installment_minor > 0),
  repaid_from_provider     TEXT,
  status                   TEXT NOT NULL CHECK (status IN ('ACTIVE','CLOSED')),
  note                     TEXT,
  created_at               TEXT NOT NULL,
  updated_at               TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE loan_repayments (
  transaction_id           TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  loan_id                  TEXT NOT NULL REFERENCES loans(id),
  principal_minor          INTEGER CHECK (principal_minor > 0),
  balance_after_minor      INTEGER CHECK (balance_after_minor >= 0),
  principal_transaction_id TEXT REFERENCES transactions(id),
  created_at               TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_loan_repayments_loan ON loan_repayments (loan_id)',
];
