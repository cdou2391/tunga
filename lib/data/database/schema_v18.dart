/// Planned payments: commitments such as rent or a subscription, and when each
/// falls due. A plan never posts anything; it's settled only by linking
/// transactions that were posted on their own.
///
/// A plan's schedule can change from a date on, so it's kept in segments, each
/// starting on its first due date. Occurrences are worked out from the
/// schedule; only one something happened to (settled, skipped, amount changed)
/// is stored, with the amount it was then.
///
/// Also built-in expense categories for Subscriptions, Bills and Software,
/// unless the person already has an expense category by that name.
const List<String> schemaV18 = [
  // The first schema had a simpler table by this name that nothing ever used.
  'DROP INDEX IF EXISTS ix_planned_due',
  'DROP TABLE IF EXISTS planned_payments',
  '''
CREATE TABLE planned_payments (
  id                TEXT NOT NULL PRIMARY KEY,
  kind              TEXT NOT NULL CHECK (kind IN ('ONE_TIME','RECURRING','LOAN_INSTALLMENT')),
  title             TEXT NOT NULL,
  currency          TEXT NOT NULL,
  beneficiary_id    TEXT REFERENCES beneficiaries(id),
  category_id       TEXT REFERENCES categories(id),
  source_account_id TEXT REFERENCES tracked_accounts(ledger_account_id),
  status            TEXT NOT NULL CHECK (status IN ('ACTIVE','PAUSED','ARCHIVED')),
  note              TEXT,
  created_at        TEXT NOT NULL,
  updated_at        TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE planned_schedules (
  plan_id      TEXT NOT NULL REFERENCES planned_payments(id),
  starts_on    TEXT NOT NULL,
  repeat       TEXT NOT NULL CHECK (repeat IN ('ONCE','WEEKLY','MONTHLY','YEARLY')),
  amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
  ends_on      TEXT,
  created_at   TEXT NOT NULL,
  PRIMARY KEY (plan_id, starts_on)
) STRICT
''',
  '''
CREATE TABLE planned_pauses (
  plan_id TEXT NOT NULL REFERENCES planned_payments(id),
  from_on TEXT NOT NULL,
  to_on   TEXT,
  PRIMARY KEY (plan_id, from_on)
) STRICT
''',
  '''
CREATE TABLE planned_occurrences (
  plan_id      TEXT NOT NULL REFERENCES planned_payments(id),
  due_on       TEXT NOT NULL,
  amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
  state        TEXT CHECK (state IN ('SKIPPED','CANCELLED','SETTLED_DIFFERENT')),
  updated_at   TEXT NOT NULL,
  PRIMARY KEY (plan_id, due_on)
) STRICT
''',
  '''
CREATE TABLE planned_settlements (
  plan_id        TEXT NOT NULL,
  due_on         TEXT NOT NULL,
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  amount_minor   INTEGER NOT NULL CHECK (amount_minor > 0),
  currency       TEXT NOT NULL,
  created_at     TEXT NOT NULL,
  PRIMARY KEY (plan_id, due_on, transaction_id),
  FOREIGN KEY (plan_id, due_on) REFERENCES planned_occurrences(plan_id, due_on)
) STRICT
''',
  'CREATE INDEX ix_planned_settlements_transaction ON planned_settlements (transaction_id)',
  // A suggestion the person turned down isn't made again.
  '''
CREATE TABLE planned_suggestions_dismissed (
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  plan_id        TEXT NOT NULL,
  due_on         TEXT NOT NULL,
  PRIMARY KEY (transaction_id, plan_id, due_on)
) STRICT
''',
  // A payment started from a plan settles that occurrence once it's posted.
  'ALTER TABLE payment_intents ADD COLUMN planned_plan_id TEXT',
  'ALTER TABLE payment_intents ADD COLUMN planned_due_on TEXT',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:subscriptions', 'EXPENSE', 'Subscriptions', '2026-11-13T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'subscriptions'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:subscriptions', id, 'subscriptions', created_at
FROM ledger_accounts WHERE id = 'category_account:subscriptions'
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:bills', 'EXPENSE', 'Bills', '2026-11-13T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'bills'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:bills', id, 'bills', created_at
FROM ledger_accounts WHERE id = 'category_account:bills'
''',
  '''
INSERT INTO ledger_accounts (id, kind, name, created_at)
SELECT 'category_account:software', 'EXPENSE', 'Software', '2026-11-13T00:00:00.000Z'
WHERE NOT EXISTS (
  SELECT 1 FROM ledger_accounts a JOIN categories c ON c.ledger_account_id = a.id
  WHERE a.kind = 'EXPENSE' AND lower(trim(a.name)) = 'software'
)
''',
  '''
INSERT INTO categories (id, ledger_account_id, icon_key, updated_at)
SELECT 'category:software', id, 'software', created_at
FROM ledger_accounts WHERE id = 'category_account:software'
''',
];
