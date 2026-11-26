/// Planned payments linked from a text by themselves. The settlement is an
/// ordinary one; this says tunga made it, and what else it changed, so
/// unlinking can put that back: the transaction's category, and whether it was
/// counted as a repayment of the plan's loan.
///
/// Released only in a full release: an older app can't open this version.
const List<String> schemaV29 = [
  '''
CREATE TABLE planned_auto_links (
  plan_id         TEXT NOT NULL REFERENCES planned_payments(id),
  due_on          TEXT NOT NULL,
  transaction_id  TEXT NOT NULL REFERENCES transactions(id),
  category_before TEXT,
  category_set    TEXT,
  repays_loan     INTEGER NOT NULL DEFAULT 0 CHECK (repays_loan IN (0, 1)),
  created_at      TEXT NOT NULL,
  PRIMARY KEY (plan_id, due_on, transaction_id),
  CHECK ((category_before IS NULL) = (category_set IS NULL))
) STRICT
''',
  '''
CREATE INDEX ix_planned_auto_links_transaction
ON planned_auto_links (transaction_id)
''',
];
