/// Debt goals: paying off loans already in tunga. A goal links loans, and keeps
/// what each owed when it was linked, for good. A loan is in one goal at a
/// time, so a repayment never counts twice. The person can also say a loan is
/// settled. Nothing here posts to the ledger or changes a loan.
///
/// Released only in a full release: an older app can't open this version.
const List<String> schemaV30 = [
  '''
ALTER TABLE goals ADD COLUMN repayment_strategy TEXT
  CHECK (repayment_strategy IN ('SNOWBALL'))
''',
  '''
ALTER TABLE goals ADD COLUMN extra_repayment_minor INTEGER
  CHECK (extra_repayment_minor > 0)
''',
  'ALTER TABLE goals ADD COLUMN extra_repayment_currency TEXT',
  '''
CREATE TABLE goal_loans (
  id                         TEXT NOT NULL PRIMARY KEY,
  goal_id                    TEXT NOT NULL REFERENCES goals(id),
  loan_id                    TEXT NOT NULL REFERENCES loans(id),
  baseline_minor             INTEGER NOT NULL CHECK (baseline_minor > 0),
  baseline_currency          TEXT NOT NULL,
  baseline_at                TEXT NOT NULL,
  baseline_quality           TEXT NOT NULL
    CHECK (baseline_quality IN ('RECORDED','ESTIMATED','INCOMPLETE')),
  unlinked_at                TEXT,
  unlinked_outstanding_minor INTEGER,
  CHECK ((unlinked_at IS NULL) = (unlinked_outstanding_minor IS NULL))
) STRICT
''',
  '''
CREATE UNIQUE INDEX ux_goal_loans_current ON goal_loans (loan_id)
  WHERE unlinked_at IS NULL
''',
  'CREATE INDEX ix_goal_loans_goal ON goal_loans (goal_id)',
  '''
CREATE TRIGGER goal_loans_match BEFORE INSERT ON goal_loans
WHEN NOT EXISTS (SELECT 1 FROM goals g
                 WHERE g.id = NEW.goal_id AND g.type = 'DEBT')
  OR NOT EXISTS (SELECT 1 FROM loans l
                 WHERE l.id = NEW.loan_id
                   AND l.currency = NEW.baseline_currency)
BEGIN
  SELECT RAISE(ABORT, 'goal and loan do not match');
END
''',
  '''
CREATE TRIGGER goal_loans_baseline_fixed
BEFORE UPDATE OF id, goal_id, loan_id, baseline_minor, baseline_currency,
  baseline_at, baseline_quality ON goal_loans
BEGIN
  SELECT RAISE(ABORT, 'a baseline is permanent');
END
''',
  '''
CREATE TRIGGER goal_loans_unlinked_once
BEFORE UPDATE OF unlinked_at, unlinked_outstanding_minor ON goal_loans
WHEN OLD.unlinked_at IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'this loan was already removed');
END
''',
  '''
CREATE TRIGGER goal_loans_no_delete BEFORE DELETE ON goal_loans
BEGIN
  SELECT RAISE(ABORT, 'a baseline is permanent');
END
''',
  '''
CREATE TABLE loan_settlement_confirmations (
  id                         TEXT NOT NULL PRIMARY KEY,
  loan_id                    TEXT NOT NULL REFERENCES loans(id),
  recorded_outstanding_minor INTEGER NOT NULL,
  confirmed_at               TEXT NOT NULL,
  revoked_at                 TEXT
) STRICT
''',
  '''
CREATE UNIQUE INDEX ux_loan_settlement_current
  ON loan_settlement_confirmations (loan_id) WHERE revoked_at IS NULL
''',
  '''
CREATE TRIGGER loan_settlement_fixed
BEFORE UPDATE ON loan_settlement_confirmations
WHEN OLD.revoked_at IS NOT NULL OR NEW.id <> OLD.id
  OR NEW.loan_id <> OLD.loan_id
  OR NEW.recorded_outstanding_minor <> OLD.recorded_outstanding_minor
  OR NEW.confirmed_at <> OLD.confirmed_at
BEGIN
  SELECT RAISE(ABORT, 'a confirmation is only revoked');
END
''',
  '''
CREATE TRIGGER loan_settlement_no_delete
BEFORE DELETE ON loan_settlement_confirmations
BEGIN
  SELECT RAISE(ABORT, 'a confirmation is only revoked');
END
''',
];
