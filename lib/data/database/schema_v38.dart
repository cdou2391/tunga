/// Paying from Airtel Money: tunga dials Airtel's USSD codes, so an Airtel
/// Money wallet in francs becomes somewhere payments can come from, as an MTN
/// MoMo wallet is. One already given a provider, even turned off, is left as
/// it is.
const List<String> schemaV38 = [
  '''
INSERT INTO funding_sources (ledger_account_id, provider, enabled, updated_at)
SELECT t.ledger_account_id, 'Airtel Money', 1,
       strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
FROM tracked_accounts t
JOIN ledger_accounts a ON a.id = t.ledger_account_id
WHERE t.account_type = 'MOBILE_WALLET'
  AND t.institution = 'Airtel Money'
  AND a.currency = 'RWF'
  AND t.archived_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM funding_sources f
                  WHERE f.ledger_account_id = t.ledger_account_id)
''',
];
