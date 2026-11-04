/// Lets one tracked account be the favorite. The index allows many accounts
/// that aren't the favorite, but only one that is.
const List<String> schemaV3 = [
  '''
ALTER TABLE tracked_accounts ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0
  CHECK (is_favorite IN (0,1))
''',
  '''
CREATE UNIQUE INDEX ux_one_favorite ON tracked_accounts (is_favorite)
  WHERE is_favorite = 1
''',
];
