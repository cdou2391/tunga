/// Planned income: a plan can be money coming in, such as a salary, rather
/// than a payment going out. Every plan saved before is a payment.
const List<String> schemaV25 = [
  "ALTER TABLE planned_payments ADD COLUMN direction TEXT NOT NULL "
      "DEFAULT 'OUT' CHECK (direction IN ('OUT','IN'))",
];
