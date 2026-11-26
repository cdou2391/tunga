/// Budgets: a spending limit for one expense category or a group of them,
/// each cycle. A budget is a plan, never money: it moves no balance and
/// writes no ledger entry. What was spent comes from the ledger, as Insights
/// counts it.
///
/// A cycle is named by the calendar month it's called by, `YYYY-MM`: from
/// the 1st, that month; from the 25th, the month it ends in, so 25 Oct –
/// 24 Nov is `2026-11`. Cycles follow Month starts on, as Insights does.
///
/// A category is in at most one budget in any cycle; the ledger code checks
/// that, since a key can't. Membership has the cycles it covers, so moving a
/// category from a cycle on leaves earlier cycles as they were. An amount set
/// for one cycle overrides the budget's own for that cycle only. A planned
/// payment can be included in one budget, so To spend protects it once.
const List<String> schemaV33 = [
  '''
CREATE TABLE budgets (
  id           TEXT NOT NULL PRIMARY KEY,
  name         TEXT NOT NULL CHECK (length(trim(name)) > 0),
  currency     TEXT NOT NULL,
  amount_minor INTEGER NOT NULL CHECK (amount_minor >= 0),
  kind         TEXT NOT NULL DEFAULT 'DISCRETIONARY'
    CHECK (kind IN ('ESSENTIAL', 'DISCRETIONARY')),
  from_cycle   TEXT NOT NULL CHECK (from_cycle GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]'),
  until_cycle  TEXT CHECK (until_cycle GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]'),
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL,
  CHECK (until_cycle IS NULL OR until_cycle > from_cycle)
) STRICT
''',
  '''
CREATE TABLE budget_categories (
  budget_id   TEXT NOT NULL REFERENCES budgets(id),
  category_id TEXT NOT NULL REFERENCES categories(id),
  from_cycle  TEXT NOT NULL CHECK (from_cycle GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]'),
  until_cycle TEXT CHECK (until_cycle GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]'),
  PRIMARY KEY (budget_id, category_id, from_cycle),
  CHECK (until_cycle IS NULL OR until_cycle > from_cycle)
) STRICT
''',
  'CREATE INDEX ix_budget_categories_category ON budget_categories (category_id)',
  '''
CREATE TABLE budget_cycle_amounts (
  budget_id    TEXT NOT NULL REFERENCES budgets(id),
  cycle        TEXT NOT NULL CHECK (cycle GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]'),
  amount_minor INTEGER NOT NULL CHECK (amount_minor >= 0),
  updated_at   TEXT NOT NULL,
  PRIMARY KEY (budget_id, cycle)
) STRICT
''',
  '''
CREATE TABLE budget_plan_links (
  plan_id    TEXT NOT NULL PRIMARY KEY REFERENCES planned_payments(id),
  budget_id  TEXT NOT NULL REFERENCES budgets(id),
  created_at TEXT NOT NULL
) STRICT
''',
  'CREATE INDEX ix_budget_plan_links_budget ON budget_plan_links (budget_id)',
];
