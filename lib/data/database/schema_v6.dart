/// Lets an account be left out of net worth, such as one holding money that
/// isn't the person's own. Every existing account still counts.
const List<String> schemaV6 = [
  '''
ALTER TABLE tracked_accounts ADD COLUMN in_net_worth INTEGER NOT NULL DEFAULT 1
  CHECK (in_net_worth IN (0,1))
''',
];
