/// Accounts found in the person's texts that they chose not to add, such as
/// `momo` or `bk:6359`, so they aren't offered again.
const List<String> schemaV16 = [
  '''
CREATE TABLE skipped_found_accounts (
  account_key TEXT PRIMARY KEY
)
''',
];
