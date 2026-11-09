/// Informational provider messages live outside the financial ledger.
const List<String> schemaV8 = [
  '''
CREATE TABLE service_notices (
  id          TEXT NOT NULL PRIMARY KEY,
  sender      TEXT NOT NULL CHECK (sender = 'MoMo'),
  body        TEXT NOT NULL CHECK (length(trim(body)) > 0),
  body_key    TEXT NOT NULL,
  received_at TEXT NOT NULL,
  read_at     TEXT,
  UNIQUE (sender, body_key)
) STRICT
''',
  'CREATE INDEX ix_notices_received ON service_notices (received_at DESC)',
];
