/// Merchant places: where the person paid a merchant in tunga, so Pay can
/// suggest the merchant they're standing at. A payment holds the reading taken
/// when it was dialled until it's posted; only then does it become a place.
/// Settings that belong with the data, such as whether places are recorded,
/// are kept in app_settings.
const List<String> schemaV24 = [
  '''
CREATE TABLE merchant_places (
  id                TEXT NOT NULL PRIMARY KEY,
  merchant_code     TEXT NOT NULL,
  latitude          REAL NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude         REAL NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  accuracy_m        REAL NOT NULL CHECK (accuracy_m >= 0),
  payment_intent_id TEXT UNIQUE REFERENCES payment_intents(id),
  recorded_at       TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_merchant_places_code ON merchant_places (merchant_code)',
  'ALTER TABLE payment_intents ADD COLUMN place_latitude REAL',
  'ALTER TABLE payment_intents ADD COLUMN place_longitude REAL',
  'ALTER TABLE payment_intents ADD COLUMN place_accuracy_m REAL',
  '''
CREATE TABLE app_settings (
  key   TEXT NOT NULL PRIMARY KEY,
  value TEXT NOT NULL
) STRICT
''',
];
