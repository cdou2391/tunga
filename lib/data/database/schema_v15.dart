/// Each account's balance as its provider's texts last gave it, so a text that
/// arrives on its own can be checked against the one before, as an import of
/// past texts does. `trusted_minor` is the last balance that followed on from
/// the one before; `latest_minor` is the last one given at all.
const List<String> schemaV15 = [
  '''
CREATE TABLE text_balances (
  account_id    TEXT PRIMARY KEY,
  trusted_minor INTEGER,
  latest_minor  INTEGER
)
''',
];
