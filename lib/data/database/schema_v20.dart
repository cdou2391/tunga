/// A loan's installments are a planned payment of its own, so they fall due,
/// show on Home and in Notifications, and get paid like any other plan.
const List<String> schemaV20 = [
  'ALTER TABLE planned_payments ADD COLUMN loan_id TEXT REFERENCES loans(id)',
  'CREATE INDEX ix_planned_payments_loan ON planned_payments (loan_id)',
];
