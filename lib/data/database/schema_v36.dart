/// What happened to each suggestion tunga made: shown on Home, put off,
/// turned down or acted on. One with no row hasn't been shown yet.
const List<String> schemaV36 = [
  '''
CREATE TABLE discovery_suggestions (
  key        TEXT NOT NULL PRIMARY KEY,
  state      TEXT NOT NULL
    CHECK (state IN ('SHOWN', 'SNOOZED', 'DISMISSED', 'DONE')),
  until      TEXT,
  shown_at   TEXT,
  updated_at TEXT NOT NULL
) STRICT
''',
];
