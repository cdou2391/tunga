/// Paying from Bank of Kigali: tunga opens BK Mobile with the transfer filled
/// in, so a BK account in francs becomes somewhere payments can come from, as
/// an MTN MoMo wallet is. One already given a provider, even turned off, is
/// left as it is.
const List<String> schemaV34 = [
  '''
INSERT INTO funding_sources (ledger_account_id, provider, enabled, updated_at)
SELECT t.ledger_account_id, 'Bank of Kigali', 1,
       strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
FROM tracked_accounts t
JOIN ledger_accounts a ON a.id = t.ledger_account_id
WHERE t.account_type = 'BANK'
  AND t.institution = 'Bank of Kigali'
  AND a.currency = 'RWF'
  AND t.archived_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM funding_sources f
                  WHERE f.ledger_account_id = t.ledger_account_id)
''',
];
