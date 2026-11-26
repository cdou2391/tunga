/// A name for each merchant place, such as "KG 7 Ave, Kimihurura", looked up
/// only when the person turns on place names. Null until looked up; empty when
/// the lookup found nothing, so it isn't asked again.
const List<String> schemaV32 = [
  'ALTER TABLE merchant_places ADD COLUMN place_name TEXT',
];
