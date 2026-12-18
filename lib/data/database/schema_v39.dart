/// One transfer from two texts: when the first text about a transfer between
/// the person's own accounts could only say money was paid or received, the
/// second can show it was a transfer. The transaction the first recorded then
/// becomes that transfer, instead of the money counting as spent and earned.
///
/// Only a transaction tunga recorded from a text, not yet reviewed and not
/// started in tunga, can change, and only from paid or received to a transfer,
/// with its category side moved to one of the person's own accounts in the
/// same currency. Amounts, fees and everything else stay permanent.
const List<String> schemaV39 = [
  'DROP TRIGGER transactions_identity_fixed',
  '''
CREATE TRIGGER transactions_identity_fixed
BEFORE UPDATE OF id, type, payment_intent_id, reverses_transaction_id, idempotency_key ON transactions
WHEN NEW.id IS NOT OLD.id
  OR NEW.payment_intent_id IS NOT OLD.payment_intent_id
  OR NEW.reverses_transaction_id IS NOT OLD.reverses_transaction_id
  OR NEW.idempotency_key IS NOT OLD.idempotency_key
  OR (NEW.type IS NOT OLD.type AND NOT (
        OLD.type IN ('PAYMENT', 'INCOME') AND NEW.type = 'TRANSFER'
        AND OLD.origin = 'IMPORTED' AND OLD.payment_intent_id IS NULL
        AND EXISTS (SELECT 1 FROM message_reviews WHERE transaction_id = OLD.id)))
BEGIN
  SELECT RAISE(ABORT, 'a transaction''s identity is permanent');
END
''',
  'DROP TRIGGER entries_recategorize_only',
  '''
CREATE TRIGGER entries_recategorize_only BEFORE UPDATE OF ledger_account_id ON ledger_entries
WHEN NOT (
  (SELECT kind FROM ledger_accounts WHERE id = OLD.ledger_account_id) IN ('INCOME', 'EXPENSE')
  AND (
    (SELECT kind FROM ledger_accounts WHERE id = NEW.ledger_account_id)
      IS (SELECT kind FROM ledger_accounts WHERE id = OLD.ledger_account_id)
    OR (
      OLD.line = 'PRINCIPAL'
      AND EXISTS (SELECT 1 FROM tracked_accounts
                  WHERE ledger_account_id = NEW.ledger_account_id)
      AND (SELECT currency FROM ledger_accounts WHERE id = NEW.ledger_account_id)
        = OLD.currency
      AND EXISTS (SELECT 1 FROM transactions t
                  JOIN message_reviews r ON r.transaction_id = t.id
                  WHERE t.id = OLD.transaction_id AND t.type = 'TRANSFER'
                    AND t.origin = 'IMPORTED')
    )
  )
)
BEGIN
  SELECT RAISE(ABORT, 'only a category can change');
END
''',
];
