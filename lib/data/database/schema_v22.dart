/// Phone reminders for planned payments: how many days before each due date,
/// or none, and whether the reminder shows the amount.
const List<String> schemaV22 = [
  'ALTER TABLE planned_payments ADD COLUMN remind_days INTEGER '
      'CHECK (remind_days IN (0, 1, 3))',
  'ALTER TABLE planned_payments ADD COLUMN remind_amount INTEGER NOT NULL '
      'DEFAULT 0',
];
