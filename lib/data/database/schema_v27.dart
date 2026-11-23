/// Repairs MTN eligibility left behind by wallet-provider edits. Funding rows
/// referenced by payment history are disabled rather than deleted. These are
/// the supported wallet rules at version 27; later rules need a new migration.
const List<String> schemaV27 = [
  '''
UPDATE funding_sources SET enabled = 0,
  updated_at = '2026-11-22T00:00:00.000Z'
WHERE provider = 'MTN MoMo' AND enabled = 1
  AND ledger_account_id NOT IN (
    SELECT t.ledger_account_id FROM tracked_accounts t
    JOIN ledger_accounts a ON a.id = t.ledger_account_id
    WHERE t.account_type = 'MOBILE_WALLET' AND a.currency = 'RWF'
      AND t.institution = 'MTN MoMo'
  )
''',
  '''
INSERT INTO funding_sources (ledger_account_id, provider, enabled, updated_at)
SELECT t.ledger_account_id, 'MTN MoMo', 1, '2026-11-22T00:00:00.000Z'
FROM tracked_accounts t JOIN ledger_accounts a ON a.id = t.ledger_account_id
WHERE t.account_type = 'MOBILE_WALLET' AND a.currency = 'RWF'
  AND t.institution = 'MTN MoMo'
  AND NOT EXISTS (
    SELECT 1 FROM funding_sources f
    WHERE f.ledger_account_id = t.ledger_account_id
      AND f.provider = 'MTN MoMo' AND f.enabled = 1
  )
ON CONFLICT(ledger_account_id) DO UPDATE SET
  provider = excluded.provider, enabled = 1, updated_at = excluded.updated_at
''',
];
