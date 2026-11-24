/// Savings goals. A goal only says what money is for: money reserved for one
/// stays in its account, and nothing here posts to the ledger or changes a
/// balance. What's reserved is the sum of append-only events, so every change
/// can be traced. Using money can point at a payment already recorded, which
/// counts as used once.
///
/// Debt goals share `goals`, and come later with tables of their own.
///
/// Released only in a full release: an older app can't open this version.
const List<String> schemaV28 = [
  '''
CREATE TABLE goals (
  id           TEXT NOT NULL PRIMARY KEY,
  type         TEXT NOT NULL CHECK (type IN ('SAVINGS','DEBT')),
  name         TEXT NOT NULL CHECK (trim(name) <> ''),
  currency     TEXT,
  target_minor INTEGER CHECK (target_minor > 0),
  target_on    TEXT,
  status       TEXT NOT NULL CHECK (status IN ('ACTIVE','PAUSED','COMPLETED','ARCHIVED')),
  completed_at TEXT,
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL,
  CHECK (CASE type
    WHEN 'SAVINGS' THEN currency IS NOT NULL AND target_minor IS NOT NULL
    ELSE currency IS NULL AND target_minor IS NULL END)
) STRICT
''',
  '''
CREATE TABLE goal_allocation_events (
  operation_id        TEXT NOT NULL,
  leg                 INTEGER NOT NULL CHECK (leg IN (1, 2)),
  goal_id             TEXT NOT NULL REFERENCES goals(id),
  account_id          TEXT NOT NULL REFERENCES tracked_accounts(ledger_account_id),
  kind                TEXT NOT NULL CHECK (kind IN ('ALLOCATE','RELEASE','MOVE','USE','UNDO_USE')),
  amount_minor        INTEGER NOT NULL CHECK (amount_minor <> 0),
  undoes_operation_id TEXT,
  note                TEXT,
  created_at          TEXT NOT NULL,
  PRIMARY KEY (operation_id, leg),
  FOREIGN KEY (undoes_operation_id, leg)
    REFERENCES goal_allocation_events(operation_id, leg),
  CHECK ((kind = 'UNDO_USE') = (undoes_operation_id IS NOT NULL)),
  CHECK (CASE kind
    WHEN 'MOVE' THEN (leg = 1 AND amount_minor < 0) OR (leg = 2 AND amount_minor > 0)
    WHEN 'RELEASE' THEN leg = 1 AND amount_minor < 0
    WHEN 'USE' THEN leg = 1 AND amount_minor < 0
    ELSE leg = 1 AND amount_minor > 0 END)
) STRICT
''',
  '''
CREATE INDEX ix_goal_events_goal ON goal_allocation_events (goal_id, account_id)
''',
  '''
CREATE INDEX ix_goal_events_account ON goal_allocation_events (account_id)
''',
  '''
CREATE UNIQUE INDEX ux_goal_events_undo ON goal_allocation_events (undoes_operation_id)
  WHERE undoes_operation_id IS NOT NULL
''',
  '''
CREATE TABLE goal_usage_links (
  id             TEXT NOT NULL PRIMARY KEY,
  operation_id   TEXT NOT NULL,
  leg            INTEGER NOT NULL DEFAULT 1 CHECK (leg = 1),
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  created_at     TEXT NOT NULL,
  ended_at       TEXT,
  FOREIGN KEY (operation_id, leg) REFERENCES goal_allocation_events(operation_id, leg)
) STRICT
''',
  '''
CREATE UNIQUE INDEX ux_goal_usage_transaction ON goal_usage_links (transaction_id)
  WHERE ended_at IS NULL
''',
  '''
CREATE UNIQUE INDEX ux_goal_usage_operation ON goal_usage_links (operation_id)
  WHERE ended_at IS NULL
''',
  '''
CREATE TRIGGER goal_events_match BEFORE INSERT ON goal_allocation_events
WHEN NOT EXISTS (
  SELECT 1 FROM goals g
  JOIN ledger_accounts a ON a.id = NEW.account_id AND a.currency = g.currency
  WHERE g.id = NEW.goal_id AND g.type = 'SAVINGS')
BEGIN
  SELECT RAISE(ABORT, 'goal and account do not match');
END
''',
  '''
CREATE TRIGGER goal_events_eligible BEFORE INSERT ON goal_allocation_events
WHEN NEW.amount_minor > 0 AND NOT EXISTS (
  SELECT 1 FROM tracked_accounts t
  WHERE t.ledger_account_id = NEW.account_id
    AND t.account_type IN ('BANK','CASH','MOBILE_WALLET','PREPAID_CARD','SAVINGS'))
BEGIN
  SELECT RAISE(ABORT, 'account cannot hold a goal');
END
''',
  '''
CREATE TRIGGER goal_events_not_negative BEFORE INSERT ON goal_allocation_events
WHEN NEW.amount_minor < 0 AND NEW.amount_minor + (
  SELECT COALESCE(SUM(e.amount_minor), 0) FROM goal_allocation_events e
  WHERE e.goal_id = NEW.goal_id AND e.account_id = NEW.account_id) < 0
BEGIN
  SELECT RAISE(ABORT, 'more than is reserved');
END
''',
  '''
CREATE TRIGGER goal_events_no_update BEFORE UPDATE ON goal_allocation_events
BEGIN
  SELECT RAISE(ABORT, 'goal events are append-only');
END
''',
  '''
CREATE TRIGGER goal_events_no_delete BEFORE DELETE ON goal_allocation_events
BEGIN
  SELECT RAISE(ABORT, 'goal events are append-only');
END
''',
];
