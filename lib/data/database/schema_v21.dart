/// tunga works out a repayment's interest from the loan's rate: what's left,
/// times the rate, for the days since the last repayment, or since
/// `interest_from` for the first one. A split worked out this way is marked,
/// and the lender's own figure can replace it.
const List<String> schemaV21 = [
  'ALTER TABLE loans ADD COLUMN interest_from TEXT',
  'ALTER TABLE loan_repayments ADD COLUMN is_estimated INTEGER NOT NULL DEFAULT 0',
];
