/// Which provider message answered for a recorded movement on an account. The
/// same movement can be texted twice, by two senders with two references; each
/// movement answers for only one message of each kind (a bank alert, a bank
/// notification, a transfer text, an MTN text) per account, so two real
/// movements of the same amount, texted the same way, aren't taken for one.
const List<String> schemaV14 = [
  '''
CREATE TABLE message_claims (
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  account_id     TEXT NOT NULL,
  message_key    TEXT NOT NULL,
  source         TEXT NOT NULL,
  PRIMARY KEY (transaction_id, account_id, source)
)
''',
];
