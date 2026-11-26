# tunga — Goals Feature Implementation Plan

| Field | Value |
|---|---|
| Status | Approved; Milestone 1 released in 0.51.0; Milestone 3 released in 0.53.0 |
| Checked against | tunga 0.50.1, commit `dc61dd8`, database version 27 |
| Covers | Milestones 1 and 3 in full; integration contracts for Milestones 2 and 4 |

**Objective:** let people reserve money for what they're saving toward, and track paying off their loans, using what tunga already records.

**Central rule:** Goals records intentions. The ledger stays the only source of truth for money. Goals adds no second ledger, no duplicate loans, and no artificial transactions.

No application code is included in this plan.

## 1. Scope

| Milestone | Feature | In this plan |
|---|---|---|
| 1 | Savings Goals | Full specification |
| 2 | To spend | Dependencies and contract only |
| 3 | Debt Repayment Goals | Full specification |
| 4 | Advisory | Dependencies only |

Section 12 lists what's deferred.

## 2. Validated architecture

Each assumption was checked in the code.

| Area | What the code does | Effect on Goals |
|---|---|---|
| Balances | Never stored. A balance is the sum of its ledger entries. | Reserved and backed amounts are also derived, never stored. |
| Account types | Bank, savings, cash, mobile wallet, credit card, prepaid card, investment, other. | Section 3.2 lists the eligible ones. |
| Type and currency | Fixed when an account is created. `updateAccount` can't change either. | Reclassification can't happen today. Eligibility is still checked on every read. |
| Deletion | Accounts can't be deleted. Transactions and entries are protected by triggers. | Goals uses plain foreign keys, with no cascades. |
| Archiving | Allowed with a balance. The account keeps its balance, leaves net worth, and takes no new activity. | Its reservations stay, but aren't backed (section 3.7). |
| Net worth | An account can be left out, for example when it holds someone else's money. | It can't back a goal. |
| Loans | Not tracked accounts. Each has its own liability ledger account. | A foreign key to `tracked_accounts` excludes them. |
| Transfers | One transaction between two accounts. Nothing links it to a reservation. | Reservations don't follow transfers (section 3.5). |
| Corrections | A reversal or refund is a new transaction linked by `reverses_transaction_id`. Some can be partial. | Linked usage must allow for both. |
| Unresolved payments | A dialled payment that isn't confirmed has no ledger entries. | It doesn't lower a balance yet (section 13). |
| Planned payments | Never post anything. Settlements link existing transactions and can't exceed what moved. | Goals follows the same link-only pattern. |
| Loan repayments | Normal payments. Only a known or estimated principal part lowers the loan. | See section 4. |
| Insights tabs | Month, Trends, Progress. | Goals progress goes in Progress. |
| Privacy | One saved choice, `BalancePrivacyStore`, used by Home and Insights. More, Accounts, Loans and the Activity list don't receive it. | It must be passed through More to Goals. |
| Audit | `audit_log` takes any entity type. | Goal edits go there; no new history table. |
| Database | Forward-only migrations, each in one transaction, after copying the file. A newer database is refused. | Section 6. |
| Backup | Exports the whole database and compares its exact schema on restore. | Goals tables are included; migration text can't change after release. |
| Shorebird | Automatic updates are on. A patch can roll back to its base release. | Goals needs a full release (section 6.4). |
| Month cycle | Profile → Month starts on: the 1st or the 25th. | To spend reuses it (section 7.2). |

### Code structure

- `GoalBook` in `lib/goals/`, exposed as `ledger.goals`, like `PlannedBook` and `MerchantPlaces`.
- It reads accounts and loans through existing code, and writes only Goals tables and `audit_log`.
- It never calls a ledger posting method.
- Calculations are plain functions over loaded data, so they can be tested without a screen.

## 3. Savings Goals

### 3.1 Terms

| Term | Meaning |
|---|---|
| **Target** | What the person wants to reach. |
| **Reserved** | Money currently allocated to the goal: the sum of its allocation events, per account and in total. An intention, not an asset. |
| **Backed** | The part of Reserved that the recorded balances of its source accounts support. |
| **Used** | Money genuinely spent toward the goal, by an explicit Use money, less any of it that came back. |
| **Progress** | Backed + Used. |
| **Remaining** | `max(0, Target − Progress)`. |
| **Available to reserve** | What an account holds beyond all its reservations. Also called unallocated. |

```text
Progress            = Backed + Used
Progress percentage = min(100%, Progress ÷ Target × 100)
```

**Example:** a laptop goal of RWF 500,000 with 400,000 reserved. After using 300,000 on the purchase, 100,000 stays reserved and 300,000 is used. Progress stays at RWF 400,000, or 80%.

- Reserving counts only as far as it's backed. An allocation record alone never raises progress.
- Using money on its goal doesn't change progress. Releasing it lowers progress.
- Moving a reservation never raises progress by itself.
- Spending that isn't explicitly associated with the goal never counts as Used.
- A payment counts as usage once. A refund or reversal lowers Used.
- While a shared shortfall makes Backed a range, Progress and Remaining are ranges too, labelled as uncertain. tunga doesn't choose which goal loses backing.

Reserving never changes a balance, net worth, income, expenses, Activity or Insights figures.

### 3.2 Eligible accounts

| Eligible | Not eligible |
|---|---|
| Bank, cash, mobile wallet, prepaid card, savings | Credit card, investment, other, loan liability |

An account must also be active, count in net worth, and use the goal's currency. A goal's currency can change only while it has no allocation history.

### 3.3 Calculations

For account *a* and goal *g*, with `R(g,a)` the goal's reservation there:

```text
Usable(a)     = max(0, recorded balance)   when a is eligible
              = 0                          otherwise
Reserved(a)   = sum of R(g,a) over every goal, whatever its status
Available(a)  = max(0, Usable(a) − Reserved(a))
Shortfall(a)  = max(0, Reserved(a) − Usable(a))

BackedMin(g,a) = max(0, Usable(a) − (Reserved(a) − R(g,a)))   at most R(g,a)
BackedMax(g,a) = min(R(g,a), Usable(a))
```

A goal's backed range is the sum across its accounts. With no shortfall, both ends equal what's reserved.

**Underfunded:** the goal has a reservation in an account with a shortfall. It's derived, so it's never stored and can't go stale.

### 3.4 Underfunded accounts

Example: a bank account holds RWF 500,000. Goal A reserves 400,000 there and Goal B 200,000.

| | Reserved | Backed |
|---|---|---|
| Account | 600,000 | 500,000 |
| Goal A | 400,000 | 300,000 – 400,000 |
| Goal B | 200,000 | 100,000 – 200,000 |

The shortfall is RWF 100,000. It belongs to the account, so it isn't assigned to either goal.

**Rules**
- All allocation records stay as they are.
- Every goal with a reservation in that account is flagged.
- If only one goal uses the account, its backed amount is exact.
- No new reservation is accepted from that account.
- Releasing, moving out, and using money are always allowed.
- It clears by itself when the balance covers the reservations again, or when enough is released, moved or used.

**Screens**
- Goal: "RWF 100,000 short in Bank", with Reserved and Backed on separate lines.
- A shared shortfall shows Backed and Progress as ranges, with "Uncertain".
- Actions: Release, Move, Use.

### 3.5 Operations

Each form creates one `operation_id` when it opens, so a double tap can't repeat it. Each operation runs in one `BEGIN IMMEDIATE` transaction and re-reads balances inside it.

| Operation | Events | Checks |
|---|---|---|
| Allocate | +amount | Goal active or paused; account eligible; amount ≤ Available |
| Release | −amount | Amount ≤ R(g,a); allowed on any account |
| Move | −amount and +amount, as two legs of one operation | Amount ≤ R(g,a); different accounts, same currency; destination eligible with enough Available |
| Use money | −amount, optional link to a payment | Amount ≤ R(g,a); link rules below |
| Undo use | +amount, pointing at the use | Not undone before; account eligible with enough Available; linked payment has no correction |

**Move allocation** changes which account backs the goal. It doesn't move real money. Likewise, a real transfer doesn't move a reservation. The Move form says "This doesn't transfer money."

**Use money** ends a reservation because the money was spent on the goal. It records no payment.

- **With a link:** the person picks a payment tunga already has. The payment isn't changed or duplicated.
- **Without a link:** it's marked as reported by the person. A payment can be linked later, which adds only the link.

**Which payments can be linked**
- A payment or expense that took money out of the reservation's account, in the goal's currency.
- Not a transfer, correction, opening balance or adjustment.
- Not corrected in any part, and not waiting for review.
- For at most what left that account, including its fee.
- Not already linked: one payment counts as goal usage once, across all goals.

**Corrections afterwards**
- A full reversal or refund: the use counts as 0.
- A partial one: the use counts as at most what's left of the payment.
- The goal shows "Payment returned". Returned money isn't reserved again by itself; the person can allocate it normally.

### 3.6 Status and completion

| Status | Meaning |
|---|---|
| Active | Normal. |
| Paused | Keeps its reservations and history. It's left out of future guidance. Nothing financial changes, and every operation still works. |
| Completed | Set by the person. Keeps its reservations until released or used. |
| Archived | Kept for history, with nothing reserved. |

- **Target reached** is derived: the lowest Progress ≥ Target.
- **Complete** is offered when the target is reached. tunga never completes a goal by itself.
- **After completing:** release, move, use and undo still work. Allocating needs the goal reopened.
- **If it becomes underfunded later**, it stays Completed, with the flag.
- **Using or releasing afterwards** doesn't reopen it. Its history shows what happened.
- **Reopen** returns it to Active and clears `completed_at`.
- **Editing** the name, target or date keeps all events and is audited. Raising a completed goal's target needs it reopened first.
- **Archive** with money reserved asks to release all of it, and does both in one transaction. Cancelling changes nothing. Restoring returns it to Active with nothing reserved.

### 3.7 Account changes

| Change | What happens | How to resolve |
|---|---|---|
| Archived | Reservations stay; Usable is 0. The archive dialog first says how many goals have money reserved there, with no amount, since amounts may be hidden. | Unarchive, move, release or use |
| Left out of net worth | Same, with its own reason shown | Count it again, move, release or use |
| Ineligible type | Not possible today. If a later version allows it, the same rules apply. | Move or release |
| Deleted | Not possible. A foreign key also prevents it. | — |
| Balance below its reservations | Section 3.4 | Add money, move, release or use |

A reservation is never removed because an account changed.

## 4. Debt Repayment Goals

A Debt Goal links existing loans. It creates no loans, repayments or principal postings, and starts no payment.

### 4.1 Linking and baselines

Linking a loan records, once:
- its recorded outstanding balance and currency;
- the date and time;
- the quality of that balance (section 4.3).

**Rules**
- Only an active loan with a recorded balance above zero can be linked.
- A loan can be in one Debt Goal at a time, so a repayment never counts twice.
- A baseline can't be edited.
- Removing a loan keeps its baseline, the date, and its balance then.
- Adding it back creates a new link with a new baseline.
- A loan's original amount is optional, so it's never the baseline.

### 4.2 Progress

For each linked loan, from its baseline date. A repayment made earlier that day but recorded after the baseline counts too, as the baseline doesn't include it.

| Figure | Source |
|---|---|
| Paid | All uncorrected repayments, without fees |
| Confirmed principal | Principal from the person or the lender |
| Estimated principal | Principal tunga worked out from the rate (`is_estimated`) |
| Unknown split | Paid amounts with no principal recorded |
| Recorded outstanding | The loan's ledger balance |
| Other balance changes | `(Baseline − Outstanding) − Confirmed − Estimated` |

"Other balance changes" is needed because an older repayment can be split after linking, and a split can be corrected. Those lower or raise the balance without being progress since the goal began. The line shows only when it isn't zero.

**How the percentage reads**

| Situation | Shown |
|---|---|
| All principal confirmed, no other changes | "40% repaid" |
| Some principal estimated | "About 40%" |
| Any split unknown | "At least 40%", from confirmed principal only |
| Other balance changes, or a partly corrected repayment | No percentage; the amounts only |

An unknown split never counts as principal. An estimate is always labelled.

**Corrections:** a full reversal or refund already removes the repayment and puts its principal back on the loan, so progress follows. `loanRepayments` also leaves out a repayment that's only partly corrected, while its principal stays off the loan. The goal therefore needs its own read-only query that lists these as "Partly corrected", outside the confirmed figures.

### 4.3 Balance quality

| Quality | When |
|---|---|
| Recorded | Every repayment has a confirmed principal |
| Estimated | At least one principal is estimated, and none is unknown |
| Incomplete | Any split is unknown, a repayment is partly corrected, or the balance is below zero |

With no repayments recorded, the quality is Recorded. All of these are balances in tunga, not checked with the lender.

### 4.4 Repaid, settled and closed

`closeLoan` doesn't check the balance, and a zero balance doesn't close a loan. Status alone never means repaid.

| Loan | Shown as | Finished in the goal |
|---|---|---|
| Active, balance above zero | Outstanding | No |
| Recorded balance of zero | "Nothing left on record" | Not until confirmed |
| Settlement confirmed, zero balance | "Settled, confirmed by you" | Yes |
| Settlement confirmed, balance above zero | "Settled, confirmed by you", with the recorded balance | No, until the balance is corrected |
| Closed, balance above zero, not confirmed | "Closed with RWF X on record" | No |
| Incomplete balance | "Balance uncertain" | Not until confirmed |

**Confirming settlement** records the date and the balance at that moment, and can be revoked. It doesn't change the loan, its status or the ledger, and it isn't counted as principal. A later repayment, or a change to the recorded balance, shows "Check this loan" without revoking it.

A Debt Goal can be completed when it has at least one current link, and every one is confirmed settled with nothing left on record. Completing and reopening are explicit.

Pausing and archiving work as for Savings Goals, with nothing to release. Archiving ends the loan links and keeps their baselines.

### 4.5 Debt Snowball

Snowball is the only strategy at first: smallest outstanding balance first.

**Ranked loans:** currently linked, active, not confirmed settled, balance above zero, and Recorded or Estimated. Incomplete loans are listed as "Needs a balance check" and aren't ranked. If there's one, the guidance says it could change the order.

**Order:** balance, then earlier maturity date, then name. With several currencies, section 4.6 applies.

**Guidance**
1. Keep paying every required installment. If one is overdue, this comes first and no extra payment is suggested.
2. Put any extra you can afford toward the smallest loan.
3. Once a loan is **confirmed** settled, its former installment could go to the next one.

The optional extra amount is entered by the person. tunga doesn't suggest one, start payments, or show interest savings or payoff dates. Balances marked estimated say so.

### 4.6 Several currencies

- Each loan shows in its own currency.
- Different currencies are never simply added.
- A combined total uses the reporting currency, only when every rate exists, and shows the currency and the oldest rate's date.
- Combined progress converts baselines and current amounts at the same current rates, so a rate change never looks like a repayment. The percentage rules in section 4.2 apply to the combination.
- With a missing or stale rate, the combined total and progress say "Unavailable"; each loan still shows.
- Snowball ranks across currencies only with every rate. Otherwise it ranks within each currency.

A rate more than 7 days old is stale.

### 4.7 Avalanche: deferred

Today a loan's rate is free text. Avalanche needs structured rates, an interest method, comparable borrowing costs, early-repayment terms, and reliable balances.

## 5. Data model

IDs are UUIDv7, amounts are integer minor units, times are UTC text, and tables are `STRICT`, as elsewhere in tunga. Milestone 1 is migration 28, in `schema_v28.dart`, with the SQL below. Milestone 3 is migration 30, in `schema_v30.dart`.

### 5.1 Milestone 1

```sql
CREATE TABLE goals (
  id           TEXT NOT NULL PRIMARY KEY,
  type         TEXT NOT NULL CHECK (type IN ('SAVINGS','DEBT')),
  name         TEXT NOT NULL CHECK (trim(name) <> ''),
  currency     TEXT,
  target_minor INTEGER CHECK (target_minor > 0),
  target_on    TEXT,
  status       TEXT NOT NULL CHECK (status IN ('ACTIVE','PAUSED','COMPLETED','ARCHIVED')),
  completed_at TEXT,
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL,
  CHECK (CASE type
    WHEN 'SAVINGS' THEN currency IS NOT NULL AND target_minor IS NOT NULL
    ELSE currency IS NULL AND target_minor IS NULL END)
) STRICT;

CREATE TABLE goal_allocation_events (
  operation_id        TEXT NOT NULL,
  leg                 INTEGER NOT NULL CHECK (leg IN (1, 2)),
  goal_id             TEXT NOT NULL REFERENCES goals(id),
  account_id          TEXT NOT NULL REFERENCES tracked_accounts(ledger_account_id),
  kind                TEXT NOT NULL CHECK (kind IN ('ALLOCATE','RELEASE','MOVE','USE','UNDO_USE')),
  amount_minor        INTEGER NOT NULL CHECK (amount_minor <> 0),
  undoes_operation_id TEXT,
  note                TEXT,
  created_at          TEXT NOT NULL,
  PRIMARY KEY (operation_id, leg),
  FOREIGN KEY (undoes_operation_id, leg)
    REFERENCES goal_allocation_events(operation_id, leg),
  CHECK ((kind = 'UNDO_USE') = (undoes_operation_id IS NOT NULL)),
  CHECK (CASE kind
    WHEN 'MOVE' THEN (leg = 1 AND amount_minor < 0) OR (leg = 2 AND amount_minor > 0)
    WHEN 'RELEASE' THEN leg = 1 AND amount_minor < 0
    WHEN 'USE' THEN leg = 1 AND amount_minor < 0
    ELSE leg = 1 AND amount_minor > 0 END)
) STRICT;

CREATE INDEX ix_goal_events_goal ON goal_allocation_events (goal_id, account_id);
CREATE INDEX ix_goal_events_account ON goal_allocation_events (account_id);
CREATE UNIQUE INDEX ux_goal_events_undo ON goal_allocation_events (undoes_operation_id)
  WHERE undoes_operation_id IS NOT NULL;

CREATE TABLE goal_usage_links (
  id             TEXT NOT NULL PRIMARY KEY,
  operation_id   TEXT NOT NULL,
  leg            INTEGER NOT NULL DEFAULT 1 CHECK (leg = 1),
  transaction_id TEXT NOT NULL REFERENCES transactions(id),
  created_at     TEXT NOT NULL,
  ended_at       TEXT,
  FOREIGN KEY (operation_id, leg) REFERENCES goal_allocation_events(operation_id, leg)
) STRICT;

CREATE UNIQUE INDEX ux_goal_usage_transaction ON goal_usage_links (transaction_id)
  WHERE ended_at IS NULL;
CREATE UNIQUE INDEX ux_goal_usage_operation ON goal_usage_links (operation_id)
  WHERE ended_at IS NULL;

CREATE TRIGGER goal_events_match BEFORE INSERT ON goal_allocation_events
WHEN NOT EXISTS (
  SELECT 1 FROM goals g
  JOIN ledger_accounts a ON a.id = NEW.account_id AND a.currency = g.currency
  WHERE g.id = NEW.goal_id AND g.type = 'SAVINGS')
BEGIN
  SELECT RAISE(ABORT, 'goal and account do not match');
END;

CREATE TRIGGER goal_events_eligible BEFORE INSERT ON goal_allocation_events
WHEN NEW.amount_minor > 0 AND NOT EXISTS (
  SELECT 1 FROM tracked_accounts t
  WHERE t.ledger_account_id = NEW.account_id
    AND t.account_type IN ('BANK','CASH','MOBILE_WALLET','PREPAID_CARD','SAVINGS'))
BEGIN
  SELECT RAISE(ABORT, 'account cannot hold a goal');
END;

CREATE TRIGGER goal_events_not_negative BEFORE INSERT ON goal_allocation_events
WHEN NEW.amount_minor < 0 AND NEW.amount_minor + (
  SELECT COALESCE(SUM(e.amount_minor), 0) FROM goal_allocation_events e
  WHERE e.goal_id = NEW.goal_id AND e.account_id = NEW.account_id) < 0
BEGIN
  SELECT RAISE(ABORT, 'more than is reserved');
END;

CREATE TRIGGER goal_events_no_update BEFORE UPDATE ON goal_allocation_events
BEGIN
  SELECT RAISE(ABORT, 'goal events are append-only');
END;

CREATE TRIGGER goal_events_no_delete BEFORE DELETE ON goal_allocation_events
BEGIN
  SELECT RAISE(ABORT, 'goal events are append-only');
END;
```

**The database enforces:** signs, currency, account type, no negative reservation, append-only events, no repeated operation, one current use per payment, and one undo per use.

**`GoalBook` enforces:** available balance, archived and net-worth state, both legs of a move, that an undo points at a `USE` with the same goal, account and amount, and which payments can be linked. Undoing a use also ends its link in the same transaction.

Available balance isn't a database rule, because balances legitimately fall later.

### 5.2 Milestone 3

Migration 30. `goal_preferences` isn't needed: the strategy and extra amount are columns on `goals`, added the way earlier migrations add columns.

```sql
ALTER TABLE goals ADD COLUMN repayment_strategy TEXT
  CHECK (repayment_strategy IN ('SNOWBALL'));
ALTER TABLE goals ADD COLUMN extra_repayment_minor INTEGER
  CHECK (extra_repayment_minor > 0);
ALTER TABLE goals ADD COLUMN extra_repayment_currency TEXT;

CREATE TABLE goal_loans (
  id                         TEXT NOT NULL PRIMARY KEY,
  goal_id                    TEXT NOT NULL REFERENCES goals(id),
  loan_id                    TEXT NOT NULL REFERENCES loans(id),
  baseline_minor             INTEGER NOT NULL CHECK (baseline_minor > 0),
  baseline_currency          TEXT NOT NULL,
  baseline_at                TEXT NOT NULL,
  baseline_quality           TEXT NOT NULL
    CHECK (baseline_quality IN ('RECORDED','ESTIMATED','INCOMPLETE')),
  unlinked_at                TEXT,
  unlinked_outstanding_minor INTEGER,
  CHECK ((unlinked_at IS NULL) = (unlinked_outstanding_minor IS NULL))
) STRICT;

CREATE UNIQUE INDEX ux_goal_loans_current ON goal_loans (loan_id)
  WHERE unlinked_at IS NULL;
CREATE INDEX ix_goal_loans_goal ON goal_loans (goal_id);

CREATE TRIGGER goal_loans_match BEFORE INSERT ON goal_loans
WHEN NOT EXISTS (SELECT 1 FROM goals g
                 WHERE g.id = NEW.goal_id AND g.type = 'DEBT')
  OR NOT EXISTS (SELECT 1 FROM loans l
                 WHERE l.id = NEW.loan_id
                   AND l.currency = NEW.baseline_currency)
BEGIN
  SELECT RAISE(ABORT, 'goal and loan do not match');
END;

CREATE TRIGGER goal_loans_baseline_fixed
BEFORE UPDATE OF id, goal_id, loan_id, baseline_minor, baseline_currency,
  baseline_at, baseline_quality ON goal_loans
BEGIN
  SELECT RAISE(ABORT, 'a baseline is permanent');
END;

CREATE TRIGGER goal_loans_unlinked_once
BEFORE UPDATE OF unlinked_at, unlinked_outstanding_minor ON goal_loans
WHEN OLD.unlinked_at IS NOT NULL
BEGIN
  SELECT RAISE(ABORT, 'this loan was already removed');
END;

CREATE TRIGGER goal_loans_no_delete BEFORE DELETE ON goal_loans
BEGIN
  SELECT RAISE(ABORT, 'a baseline is permanent');
END;

CREATE TABLE loan_settlement_confirmations (
  id                         TEXT NOT NULL PRIMARY KEY,
  loan_id                    TEXT NOT NULL REFERENCES loans(id),
  recorded_outstanding_minor INTEGER NOT NULL,
  confirmed_at               TEXT NOT NULL,
  revoked_at                 TEXT
) STRICT;

CREATE UNIQUE INDEX ux_loan_settlement_current
  ON loan_settlement_confirmations (loan_id) WHERE revoked_at IS NULL;

CREATE TRIGGER loan_settlement_fixed
BEFORE UPDATE ON loan_settlement_confirmations
WHEN OLD.revoked_at IS NOT NULL OR NEW.id <> OLD.id
  OR NEW.loan_id <> OLD.loan_id
  OR NEW.recorded_outstanding_minor <> OLD.recorded_outstanding_minor
  OR NEW.confirmed_at <> OLD.confirmed_at
BEGIN
  SELECT RAISE(ABORT, 'a confirmation is only revoked');
END;

CREATE TRIGGER loan_settlement_no_delete
BEFORE DELETE ON loan_settlement_confirmations
BEGIN
  SELECT RAISE(ABORT, 'a confirmation is only revoked');
END;
```

`GoalBook` checks that the loan is active with a balance, and that the extra amount and its currency are set together. Adding a loan again revokes an earlier confirmation.

## 6. Migration, backup and release

### 6.1 Migration
- Append one new migration per milestone. Milestone 1 is version 28. Check the next free number again before Milestone 3.
- Milestone 1 only adds tables, indexes and triggers. It changes no existing table or row.
- Milestone 3 adds columns to `goals` and new tables.
- Never edit a released migration. Restore compares exact schemas.
- The existing process makes an encrypted copy first, rolls back on failure, and checks foreign keys.
- Update `TUNGA-DATA-MODEL.md` with each migration.

### 6.2 Backup and restore

| Case | Result |
|---|---|
| Older backup into the new app | Restored, then migrated on open, with no goals |
| New backup into the new app | Goals, events, links and baselines preserved |
| New backup into an older app | Refused as a newer version |
| Undo a restore | Returns the earlier data, migrated if needed |

The backup covers the database only. The hidden-amounts choice and the month start are kept outside it, as today.

### 6.3 Downgrades
- An older app refuses a newer database and doesn't open. Nothing is lost, but the person is locked out until they update.
- There's no down-migration. Fix forward.
- The copy made before migrating lacks anything recorded afterwards, so it's for recovery only.
- Additive tables don't help an older app: the version check alone refuses it. Backward compatibility therefore means the new app reading old data, not the reverse.

### 6.4 Release
- Ship each schema change as a **full release**, never as a Shorebird patch.
- **Why:** a patch can migrate the database, then roll back to a base release that can't open it.
- Patches on the Goals release are safe while they add no migration, since their base release already supports the schema.
- Never patch an earlier release with code containing the new migration. The patch workflow takes any release version and doesn't check for migrations, so this is a manual check: compare the number of migrations with the base release's tag.
- If Goals has a fault, patch the Goals release in Dart.
- A failure loading Goals must not stop Accounts, Pay, Activity or Insights.
- **Before release:** upgrade a copy of a real version 27 database, on a phone, and take a backup first.

## 7. Integrations

### 7.1 Insights
Goals progress goes in **Insights → Progress**: active savings goals with reserved, target, remaining and flags; debt goals from Milestone 3. It uses `GoalBook`'s calculations and changes no existing figure.

### 7.2 To spend — contract only

To spend is the future tab: Safe to Spend, Daily Spending Guide, upcoming commitments, goal reservations, safety cushion and essential spending allowance.

**What Goals provides:** `ledger.goals.funding()`: for each account, its recorded balance, and what's usable, reserved, backed, short and unallocated.

**Deduction:**

```text
for each account in the starting spendable balance:
  deduct min(Reserved(a), Usable(a))
```

- Today's spendable accounts are bank, mobile wallet, cash and prepaid card, when active and in net worth. Savings accounts aren't included, so their reservations aren't deducted.
- Currencies are handled separately before any conversion.
- Reservations count whatever the goal's status, until released or used. The cycle ending doesn't change them.
- After Use money, the reservation is gone and the payment has lowered the balance, so it isn't deducted twice.

**Cycle:** reuse Month starts on. The 25th means a cycle ending on the 24th; the 1st means one ending on the last calendar day. The daily guide divides remaining flexible funds by the calendar days left, including today. The next income date isn't used.

**To settle in Milestone 2:** a planned payment meant to be paid from reserved money would be deducted twice, because nothing links a plan to a goal.

### 7.3 Advisory — later
Goal-based savings advice, spending suggestions, fee awareness, upcoming payments, Snowball recommendations and positive habits. It may read Goals; Goals doesn't depend on it.

## 8. Screens and navigation

Goals opens from **More → Goals**. There's no new bottom tab.

| Screen | Milestone | Purpose |
|---|---|---|
| Goals list | 1 | Active, completed and archived goals, with flags |
| Create or edit savings goal | 1 | Name, target, currency, optional date |
| Savings goal | 1 | Target, progress, reserved, backed, used, remaining, accounts, history |
| Allocate, Release, Move, Use money | 1 | One operation each |
| Progress section | 1 | Insights summary |
| Create or edit debt goal | 3 | Loans, Snowball, optional extra amount |
| Debt goal | 3 | Loans, baselines, repayments, guidance |
| Confirm settlement | 3 | Confirm or revoke |

Several currencies are shown separately in list totals.

**Style:** flat Material, solid colors, green accent, existing typography and spacing. No gradients or glass effects. Dark mode, small phones, 2× text, screen readers, reduced motion, and short text. A flag is never shown by color alone.

### 8.1 Privacy
- Reuse `BalancePrivacyStore` and the same saved choice. Pass it from `AppShell` through More to Goals.
- Goals list and details have the same eye button.
- **Hidden:** target, reserved, backed, used, remaining, shortfall, source-account, available, baseline, outstanding and repayment amounts, including in history, dialogs, pickers, error messages and guidance.
- **Shown:** names, dates, percentages, and amounts being typed.
- Screen-reader text uses `spokenAmount`, so it says "hidden". Bars and progress rings must not read out amounts.
- Amounts stay hidden until the choice has been read. If it can't be read, they show, as on Home and Insights.
- Screens read the choice again when opened or returned to, because the store doesn't announce changes.

## 9. Milestones

Each delivers its own data access, screens, navigation, integration and tests.

### Milestone 1 — Savings Goals
1. Migration and `GoalBook`, with calculation tests.
2. Allocate, release and move, with underfunding.
3. Use money, links, undo and corrections.
4. Account eligibility and changes, including the archive dialog.
5. Screens, privacy, More and Insights → Progress.
6. Upgrade, backup, restore and on-phone checks.

**Done when** all Milestone 1 and infrastructure criteria pass.

### Milestone 2 — To spend
A separate feature with its own plan: spending cycle, Safe to Spend, Daily Spending Guide, commitments, essential allowance, safety cushion, and the contract in section 7.2.

### Milestone 3 — Debt Repayment Goals
1. Migration, linking and baselines.
2. Repayment figures and balance quality.
3. Settlement confirmation.
4. Currencies and Snowball.
5. Screens, privacy and Insights → Progress.
6. The same infrastructure checks.

### Milestone 4 — Advisory
A separate feature with its own plan.

## 10. Testing

Use made-up data only.

**Savings**
- Two goals on one account: capacity, shortfall, ranges, recovery.
- Several allocations from one account; one goal on several accounts.
- Allocating more than available, twice quickly, and after a balance falls.
- Move: both legs or neither; no transaction; full destination; another currency; out of a short account.
- Release: partial, full, too much, from an archived account.
- Use: linked, unlinked, linked later, fee included, already linked, transfer, card payment, waiting for review.
- Correction after use: full, partial, then allocating the returned money.
- Undo: once only, without enough available, and refused after a correction.
- Archived and unarchived; left out of net worth and back; ineligible types; negative balance.
- Complete, underfunded after completing, use after completing, reopen, raise target, archive with money reserved.
- Every amount hidden, including for screen readers.

**Debt**
- Several loans; the same loan twice; closed or zero-balance loan refused.
- Baseline fixed; removing and adding back.
- Confirmed, estimated and unknown splits; estimate replaced by the lender's figure.
- A pre-baseline repayment split later.
- Full reversal; partly corrected repayment.
- Closed with a balance; zero balance; settlement confirmed, revoked, and with a balance left.
- Snowball: order, ties, uncertain loan, overdue installment, next loan only after confirmation.
- Several currencies: complete, missing and stale rates; a rate change doesn't change progress.

**Infrastructure**
- Upgrade from version 27 and from version 1, with all existing data unchanged.
- A failed migration rolls back completely.
- Each row of section 6.2.
- A newer database refused.
- Every database rule, and foreign keys.
- For every Goals operation: no change to transactions, entries, balances, net worth or Insights figures.

**Screens:** small phone, 2× text, dark mode, screen reader, and leaving a form midway.

## 11. Acceptance criteria

**Milestone 1**
1. No Goals operation posts, changes or removes a transaction or ledger entry.
2. At the time of reserving, an account's reservations can't exceed its usable balance.
3. A later shortfall flags every affected goal, assigns it to none, and clears when resolved.
4. Reserved, backed and used are always shown as different things.
5. Moving a reservation never looks like a transfer.
6. A payment counts as goal usage at most once.
7. No account change removes a reservation, and each can be resolved.
8. Nothing shows an amount while amounts are hidden.
9. Upgrade, backup and restore keep existing data and all Goals data.

**Milestone 3**
1. Baselines never change, and progress counts only from them.
2. Closing a loan, or a zero balance alone, never counts as fully repaid.
3. Unknown splits never count as principal, and estimates are always labelled.
4. No percentage is more precise than its data.
5. Snowball never suggests skipping an installment or ranks an incomplete loan.
6. Currencies are never combined without every rate.
7. Goals never changes a loan's balance, status or repayments.

**Both:** analyze is clean, all tests pass, and it's checked on a phone.

## 12. Deferred

- Reminders and notifications. Pausing affects status and later guidance only.
- A featured goal on Home.
- Debt Avalanche, interest savings and payoff dates.
- Automatic transfers or scheduled funding.
- Automatic detection of goal spending.
- Spending limits, sharing, AI advice and advanced savings suggestions.
- Investment and other accounts as sources.
- Linking a planned payment to a goal.
- Goals in the CSV export.

## 13. Known limitations

- Balances are what tunga recorded, not checked with a bank or provider.
- An unresolved payment doesn't lower a balance until it's recorded, so money can look available to reserve.
- A purchase posted before Use money can briefly make its goal underfunded.
- A credit-card purchase can't be linked. The person can use the reservation without a link.
- Editing a repayment's date can move it across a baseline.
- Loan figures depend on the splits people enter.
- A use without a linked payment is what the person says. If the money was never spent, it can be reserved again and counted twice.
- A payment made before the money was reserved can be linked.
- A loan settled for less than its recorded balance can't be brought to zero by repayments, so its goal doesn't finish. The loan can be removed from the goal.
- A loan's own screen shows its amounts when opened from a goal, even while amounts are hidden.

**Dependencies:** Milestone 2 needs Milestone 1's reservations. Milestone 4 needs Milestones 1–3. Milestone 3 needs only the `goals` table from Milestone 1.

## 14. Decisions

### Confirmed

| # | Decision |
|---|---|
| 1 | An account left out of net worth can't back a goal. If an account is archived or left out later, its allocations stay and are flagged, it takes no new ones, and the person can move or release them. |
| 2 | Money used toward a goal counts: Progress = Backed + Used (section 3.1). |
| 3 | The featured goal on Home is deferred. Milestone 1 doesn't change Home. |
| 4 | Percentages may show while amounts are hidden. Every amount is hidden, including in chart labels and screen-reader text. |
| 5 | An exchange rate may be up to 7 days old. |
| 6 | A loan is in one Debt Goal at a time. |
| 7 | Confirming settlement doesn't finish a loan that still has a recorded balance, until the balance is corrected. |

### To decide in Milestone 2

| # | Decision |
|---|---|
| 8 | A planned payment paid from reserved money would be deducted twice, because nothing links a plan to a goal |
