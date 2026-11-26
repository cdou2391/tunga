/// The first schema, as approved in docs/TUNGA-DATA-MODEL.md.
const List<String> schemaV1 = [
  '''
CREATE TABLE ledger_accounts (
  id          TEXT NOT NULL PRIMARY KEY,
  kind        TEXT NOT NULL CHECK (kind IN ('ASSET','LIABILITY','EQUITY','INCOME','EXPENSE')),
  name        TEXT NOT NULL,
  currency    TEXT,
  system_key  TEXT UNIQUE,
  created_at  TEXT NOT NULL,
  CHECK ((kind IN ('ASSET','LIABILITY')) = (currency IS NOT NULL))
) STRICT
''',
  '''
CREATE TABLE tracked_accounts (
  ledger_account_id TEXT NOT NULL PRIMARY KEY REFERENCES ledger_accounts(id),
  account_type      TEXT NOT NULL CHECK (account_type IN ('BANK','MOBILE_WALLET','CASH','SAVINGS')),
  institution       TEXT,
  masked_identifier TEXT,
  color             TEXT,
  icon              TEXT,
  sort_order        INTEGER,
  archived_at       TEXT,
  updated_at        TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE categories (
  id                TEXT NOT NULL PRIMARY KEY,
  ledger_account_id TEXT NOT NULL UNIQUE REFERENCES ledger_accounts(id),
  archived_at       TEXT,
  updated_at        TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE beneficiaries (
  id           TEXT NOT NULL PRIMARY KEY,
  display_name TEXT NOT NULL,
  party_type   TEXT NOT NULL CHECK (party_type IN ('PERSON','BUSINESS')),
  nickname     TEXT,
  note         TEXT,
  archived_at  TEXT,
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE beneficiary_destinations (
  id             TEXT NOT NULL PRIMARY KEY,
  beneficiary_id TEXT NOT NULL REFERENCES beneficiaries(id),
  kind           TEXT NOT NULL CHECK (kind IN ('PHONE','BANK_ACCOUNT','MERCHANT_CODE')),
  provider       TEXT NOT NULL,
  identifier     TEXT NOT NULL,
  archived_at    TEXT,
  created_at     TEXT NOT NULL,
  updated_at     TEXT NOT NULL
) STRICT
''',
  '''
CREATE UNIQUE INDEX ux_active_destination ON beneficiary_destinations (kind, provider, identifier)
  WHERE archived_at IS NULL
''',
  '''
CREATE TABLE funding_sources (
  ledger_account_id TEXT NOT NULL PRIMARY KEY REFERENCES tracked_accounts(ledger_account_id),
  provider          TEXT NOT NULL,
  enabled           INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0,1)),
  updated_at        TEXT NOT NULL
) STRICT
''',
  '''
CREATE TABLE payment_intents (
  id                     TEXT NOT NULL PRIMARY KEY,
  status                 TEXT NOT NULL CHECK (status IN ('INITIATION_REQUESTED','HANDOFF_STARTED',
                           'AWAITING_CONFIRMATION','USER_REPORTED_COMPLETED','CONFIRMED_BY_MESSAGE',
                           'COMPLETED','FAILED','CANCELLED','EXPIRED','REVERSED')),
  payment_kind           TEXT NOT NULL,
  provider               TEXT NOT NULL,
  source_account_id      TEXT NOT NULL REFERENCES funding_sources(ledger_account_id),
  beneficiary_id         TEXT REFERENCES beneficiaries(id),
  recipient_name         TEXT,
  destination_kind       TEXT NOT NULL,
  destination_identifier TEXT NOT NULL,
  destination_account_id TEXT REFERENCES tracked_accounts(ledger_account_id),
  amount_minor           INTEGER NOT NULL CHECK (amount_minor > 0),
  currency               TEXT NOT NULL,
  known_fee_minor        INTEGER CHECK (known_fee_minor IS NULL OR known_fee_minor >= 0),
  category_id            TEXT REFERENCES categories(id),
  note                   TEXT,
  client_key             TEXT NOT NULL UNIQUE,
  created_at             TEXT NOT NULL,
  updated_at             TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_intents_status ON payment_intents (status)',
  '''
CREATE TABLE payment_attempts (
  id             TEXT NOT NULL PRIMARY KEY,
  intent_id      TEXT NOT NULL REFERENCES payment_intents(id),
  attempt_number INTEGER NOT NULL CHECK (attempt_number >= 1),
  adapter        TEXT NOT NULL,
  handoff_result TEXT CHECK (handoff_result IN ('STARTED','FAILED')),
  started_at     TEXT NOT NULL,
  UNIQUE (intent_id, attempt_number)
) STRICT
''',
  '''
CREATE TABLE payment_status_events (
  id                 TEXT NOT NULL PRIMARY KEY,
  intent_id          TEXT NOT NULL REFERENCES payment_intents(id),
  attempt_id         TEXT REFERENCES payment_attempts(id),
  from_status        TEXT,
  to_status          TEXT NOT NULL,
  evidence_kind      TEXT NOT NULL CHECK (evidence_kind IN ('SYSTEM','USER','MESSAGE','PROVIDER')),
  provider_reference TEXT,
  occurred_at        TEXT NOT NULL,
  recorded_at        TEXT NOT NULL
) STRICT
''',
  '''
CREATE UNIQUE INDEX ux_message_reference ON payment_status_events (provider_reference)
  WHERE evidence_kind = 'MESSAGE' AND provider_reference IS NOT NULL
''',
  '''
CREATE TRIGGER status_events_no_update BEFORE UPDATE ON payment_status_events
BEGIN
  SELECT RAISE(ABORT, 'status events are append-only');
END
''',
  '''
CREATE TRIGGER status_events_no_delete BEFORE DELETE ON payment_status_events
BEGIN
  SELECT RAISE(ABORT, 'status events are append-only');
END
''',
  '''
CREATE TABLE transactions (
  id                      TEXT NOT NULL PRIMARY KEY,
  type                    TEXT NOT NULL CHECK (type IN ('INCOME','EXPENSE','PAYMENT','TRANSFER',
                            'OPENING_BALANCE','ADJUSTMENT','REFUND','REVERSAL','FEE')),
  occurred_at             TEXT NOT NULL,
  description             TEXT,
  note                    TEXT,
  origin                  TEXT NOT NULL CHECK (origin IN ('MANUAL','IMPORTED','INITIATED')),
  evidence                TEXT NOT NULL CHECK (evidence IN ('USER_RECORDED','USER_REPORTED',
                            'CONFIRMED_BY_MESSAGE','PROVIDER_CONFIRMED')),
  beneficiary_id          TEXT REFERENCES beneficiaries(id),
  counterparty_name       TEXT,
  counterparty_identifier TEXT,
  payment_intent_id       TEXT REFERENCES payment_intents(id),
  reverses_transaction_id TEXT REFERENCES transactions(id),
  related_transaction_id  TEXT REFERENCES transactions(id),
  idempotency_key         TEXT NOT NULL UNIQUE,
  created_at              TEXT NOT NULL,
  updated_at              TEXT NOT NULL
) STRICT
''',
  '''
CREATE UNIQUE INDEX ux_transactions_intent ON transactions (payment_intent_id)
  WHERE payment_intent_id IS NOT NULL
''',
  'CREATE INDEX ix_transactions_occurred ON transactions (occurred_at)',
  '''
CREATE INDEX ix_transactions_reverses ON transactions (reverses_transaction_id)
  WHERE reverses_transaction_id IS NOT NULL
''',
  '''
CREATE TABLE ledger_entries (
  id                TEXT NOT NULL PRIMARY KEY,
  transaction_id    TEXT NOT NULL REFERENCES transactions(id) DEFERRABLE INITIALLY DEFERRED,
  ledger_account_id TEXT NOT NULL REFERENCES ledger_accounts(id),
  amount_minor      INTEGER NOT NULL CHECK (amount_minor <> 0),
  currency          TEXT NOT NULL,
  line              TEXT NOT NULL DEFAULT 'PRINCIPAL' CHECK (line IN ('PRINCIPAL','FEE'))
) STRICT
''',
  'CREATE INDEX ix_entries_account ON ledger_entries (ledger_account_id, currency)',
  'CREATE INDEX ix_entries_transaction ON ledger_entries (transaction_id)',
  '''
CREATE TRIGGER transactions_must_balance AFTER INSERT ON transactions
WHEN (SELECT COUNT(*) FROM ledger_entries WHERE transaction_id = NEW.id) < 2
  OR EXISTS (SELECT 1 FROM ledger_entries WHERE transaction_id = NEW.id
             GROUP BY currency HAVING SUM(amount_minor) <> 0)
BEGIN
  SELECT RAISE(ABORT, 'transaction does not balance');
END
''',
  '''
CREATE TRIGGER entries_sealed BEFORE INSERT ON ledger_entries
WHEN EXISTS (SELECT 1 FROM transactions WHERE id = NEW.transaction_id)
BEGIN
  SELECT RAISE(ABORT, 'transaction is sealed');
END
''',
  '''
CREATE TRIGGER entries_match_account_currency BEFORE INSERT ON ledger_entries
WHEN (SELECT currency FROM ledger_accounts WHERE id = NEW.ledger_account_id) IS NOT NULL
 AND (SELECT currency FROM ledger_accounts WHERE id = NEW.ledger_account_id) <> NEW.currency
BEGIN
  SELECT RAISE(ABORT, 'entry currency does not match account');
END
''',
  '''
CREATE TRIGGER entries_amount_fixed BEFORE UPDATE OF id, transaction_id, amount_minor, currency, line
ON ledger_entries
BEGIN
  SELECT RAISE(ABORT, 'entries are permanent');
END
''',
  '''
CREATE TRIGGER entries_recategorize_only BEFORE UPDATE OF ledger_account_id ON ledger_entries
WHEN (SELECT kind FROM ledger_accounts WHERE id = OLD.ledger_account_id) NOT IN ('INCOME','EXPENSE')
  OR (SELECT kind FROM ledger_accounts WHERE id = NEW.ledger_account_id)
     IS NOT (SELECT kind FROM ledger_accounts WHERE id = OLD.ledger_account_id)
BEGIN
  SELECT RAISE(ABORT, 'only a category can change');
END
''',
  '''
CREATE TRIGGER entries_no_delete BEFORE DELETE ON ledger_entries
BEGIN
  SELECT RAISE(ABORT, 'entries are permanent');
END
''',
  '''
CREATE TRIGGER transactions_no_delete BEFORE DELETE ON transactions
BEGIN
  SELECT RAISE(ABORT, 'transactions are permanent');
END
''',
  '''
CREATE TRIGGER transactions_identity_fixed
BEFORE UPDATE OF id, type, payment_intent_id, reverses_transaction_id, idempotency_key ON transactions
BEGIN
  SELECT RAISE(ABORT, 'a transaction''s identity is permanent');
END
''',
  '''
CREATE TABLE audit_log (
  id          TEXT NOT NULL PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id   TEXT NOT NULL,
  field       TEXT NOT NULL,
  old_value   TEXT,
  new_value   TEXT,
  changed_at  TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_audit_entity ON audit_log (entity_type, entity_id)',
  '''
CREATE TABLE planned_payments (
  id                    TEXT NOT NULL PRIMARY KEY,
  title                 TEXT NOT NULL,
  amount_minor          INTEGER NOT NULL CHECK (amount_minor > 0),
  currency              TEXT NOT NULL,
  due_on                TEXT NOT NULL,
  beneficiary_id        TEXT REFERENCES beneficiaries(id),
  source_account_id     TEXT REFERENCES tracked_accounts(ledger_account_id),
  status                TEXT NOT NULL CHECK (status IN ('UPCOMING','DONE','CANCELLED')),
  posted_transaction_id TEXT REFERENCES transactions(id),
  created_at            TEXT NOT NULL,
  updated_at            TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_planned_due ON planned_payments (status, due_on)',
  // Internal accounts every database starts with. Their IDs are fixed, so they
  // are the same on every device.
  '''
INSERT INTO ledger_accounts (id, kind, name, currency, system_key, created_at) VALUES
  ('system:opening_balances',      'EQUITY',  'Opening balances',    NULL, 'opening_balances',      '2026-11-04T00:00:00.000Z'),
  ('system:balance_adjustments',   'EQUITY',  'Balance adjustments', NULL, 'balance_adjustments',   '2026-11-04T00:00:00.000Z'),
  ('system:currency_exchange',     'EQUITY',  'Currency exchange',   NULL, 'currency_exchange',     '2026-11-04T00:00:00.000Z'),
  ('system:uncategorized_income',  'INCOME',  'Uncategorized',       NULL, 'uncategorized_income',  '2026-11-04T00:00:00.000Z'),
  ('system:uncategorized_expense', 'EXPENSE', 'Uncategorized',       NULL, 'uncategorized_expense', '2026-11-04T00:00:00.000Z'),
  ('system:fees',                  'EXPENSE', 'Fees',                NULL, 'fees',                  '2026-11-04T00:00:00.000Z')
''',
  '''
INSERT INTO categories (id, ledger_account_id, updated_at) VALUES
  ('category:uncategorized_income',  'system:uncategorized_income',  '2026-11-04T00:00:00.000Z'),
  ('category:uncategorized_expense', 'system:uncategorized_expense', '2026-11-04T00:00:00.000Z'),
  ('category:fees',                  'system:fees',                  '2026-11-04T00:00:00.000Z')
''',
];
