/// Exchange rates and conversions between currencies.
///
/// Nothing existing changes: every account, entry and transaction keeps its
/// currency and amounts, so RWF data needs no conversion. Rates are text, so
/// a rate such as `1453.27` is kept exactly.
const List<String> schemaV7 = [
  // Published rates, cached for use offline. Each says where it came from and
  // when it applied, so its age can always be shown.
  '''
CREATE TABLE exchange_rates (
  id            TEXT NOT NULL PRIMARY KEY,
  base_currency TEXT NOT NULL,
  quote_currency TEXT NOT NULL CHECK (quote_currency <> base_currency),
  rate          TEXT NOT NULL,
  provider      TEXT NOT NULL,
  effective_at  TEXT NOT NULL,
  fetched_at    TEXT NOT NULL,
  UNIQUE (base_currency, quote_currency, provider, effective_at)
) STRICT
''',
  '''
CREATE INDEX ix_rates_pair ON exchange_rates
  (base_currency, quote_currency, effective_at)
''',
  // A transaction's conversion: the amount in the currency it was made in, the
  // amount it cost in the account's currency, and the rate. Like the entries,
  // it never changes once recorded.
  '''
CREATE TABLE transaction_conversions (
  transaction_id        TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  original_amount_minor INTEGER NOT NULL CHECK (original_amount_minor > 0),
  original_currency     TEXT NOT NULL,
  settled_amount_minor  INTEGER NOT NULL CHECK (settled_amount_minor > 0),
  settled_currency      TEXT NOT NULL CHECK (settled_currency <> original_currency),
  -- How many settled units one rate_base buys, or the other way round, as
  -- typed or as people quote it, so a typed rate stays exact.
  rate                  TEXT NOT NULL,
  rate_base             TEXT NOT NULL
                          CHECK (rate_base IN (original_currency, settled_currency)),
  rate_kind             TEXT NOT NULL CHECK (rate_kind IN ('ACTUAL','MANUAL','REFERENCE')),
  created_at            TEXT NOT NULL
) STRICT
''',
  '''
CREATE TRIGGER conversions_no_update BEFORE UPDATE ON transaction_conversions
BEGIN
  SELECT RAISE(ABORT, 'conversions are permanent');
END
''',
  '''
CREATE TRIGGER conversions_no_delete BEFORE DELETE ON transaction_conversions
BEGIN
  SELECT RAISE(ABORT, 'conversions are permanent');
END
''',
];
