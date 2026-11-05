/// Prepares payments for more than one way of paying, and gives every
/// transaction a short reference.
///
/// No released version wrote to the payment tables, so they are recreated
/// rather than copied. Existing transactions get a reference here, from the
/// same alphabet as `newReference`, which leaves out 0, O, 1, and I.
const List<String> schemaV5 = [
  'DROP TABLE payment_status_events',
  'DROP TABLE payment_attempts',
  'DROP TABLE payment_intents',
  '''
CREATE TABLE payment_intents (
  id                     TEXT NOT NULL PRIMARY KEY,
  reference              TEXT NOT NULL UNIQUE,
  status                 TEXT NOT NULL CHECK (status IN ('INITIATION_REQUESTED','SUBMITTED',
                           'AWAITING_CONFIRMATION','USER_REPORTED_COMPLETED','CONFIRMED_BY_MESSAGE',
                           'COMPLETED','FAILED','CANCELLED','EXPIRED','REVERSED')),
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
  id                 TEXT NOT NULL PRIMARY KEY,
  intent_id          TEXT NOT NULL REFERENCES payment_intents(id),
  attempt_number     INTEGER NOT NULL CHECK (attempt_number >= 1),
  rail               TEXT NOT NULL,
  outcome            TEXT CHECK (outcome IN ('STARTED','ACCEPTED','FAILED','UNKNOWN')),
  provider_reference TEXT,
  details            TEXT,
  started_at         TEXT NOT NULL,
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
  'ALTER TABLE transactions ADD COLUMN reference TEXT',
  '''
UPDATE transactions SET reference = 'RNG-'
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
  || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', (random() & 31) + 1, 1)
''',
  'CREATE UNIQUE INDEX ux_transactions_reference ON transactions (reference)',
  '''
CREATE TRIGGER transactions_need_reference BEFORE INSERT ON transactions
WHEN NEW.reference IS NULL
BEGIN
  SELECT RAISE(ABORT, 'a transaction needs a reference');
END
''',
  '''
CREATE TRIGGER transactions_reference_fixed BEFORE UPDATE OF reference ON transactions
WHEN NEW.reference IS NOT OLD.reference
BEGIN
  SELECT RAISE(ABORT, 'a reference is permanent');
END
''',
];
