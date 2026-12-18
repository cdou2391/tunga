/// A payment's status events found by the payment, so listing transactions
/// looks up each one's provider reference directly instead of reading every
/// event once per transaction.
const List<String> schemaV40 = [
  'CREATE INDEX ix_status_events_intent ON payment_status_events (intent_id)',
];
