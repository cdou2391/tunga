# tunga — Budgeting Implementation Plan

**Status:** Approved, with the simplifications in section 2A. Milestones 1–3 done; in test builds only (`test-budget-2`).  
**Scope:** Single-category **and grouped (multi-category)** budgets; integration contracts for the future **To spend** feature  
**Recommended delivery:** Full app release if a database migration is required; not a Shorebird patch

## 1. Objective and boundaries

Implement a lightweight, device-first budgeting feature that lets users set a spending limit for **one expense category or a group of expense categories**, distinguish essential from discretionary spending, see actual versus planned spending, and understand how much remains in the current spending cycle. A grouped budget is one shared limit across its selected categories, not separate limits for each category.

A budget is a **plan/limit**, not a bank balance, account-backed reservation, liability, income event, or ledger transaction. Creating, editing, deleting, or rolling over a budget must not change any ledger balance, net worth, loan balance, or Goals allocation. Users remain free to make payments after exceeding a budget: show a clear warning, not a hard payment block.

Budgeting must use **the same posted transaction classification as Activity and Insights**, not a separate SQL sum with different fee, loan, refund, or transfer behavior. The Goals allocation model remains the source of truth for genuinely reserved money. Planned Payments remains the source of truth for obligations.

### MVP includes

- A budget may cover **one or several existing expense categories** sharing one limit, currency, and **Essential** or **Discretionary** classification (e.g., Food covers Groceries + Restaurants).
- Each expense category belongs to **at most one effective budget in any spending cycle**, regardless of budget currency; no duplicate category spending across active budgets. A budget must contain at least one category.
- Create, view, edit, stop/restore, and adjust an individual cycle's budget; set a recurring default for future cycles.
- Amount spent, remaining, percentage used, over-budget amount, and relevant transactions.
- Category-level or grouped budgeting using existing expense category IDs. Group membership is explicit and can change for future cycles or a chosen cycle without silently rewriting history. Retain historical category IDs, including archived categories.
- Optional explicit association of a budget with an existing Planned Payment for correct commitment overlap handling.
- Clear states for incomplete categorization, missing conversion rates, and insufficient data.
- **More → Budgets** navigation, privacy and accessibility.
- Stable read contracts for future **To spend** calculations.

### Defer

Zero-based/envelope budgeting; assigning cash to budget envelopes; subcategories or hierarchy changes; household shared budgets; bank transfers; spending locks; AI-generated suggestions; automated budget amounts; rollover of unused limits; forecasts; push notifications; alert automation; merchant-based or recurring-pattern inference; budgeting against unreceived income; changes to Goals or loan accounting.

## 2. Validate the codebase before implementation

The existing code's precise behavior must be inspected and documented rather than assumed. Check:

1. The shared Activity/Insights `Spent` classification: `PAYMENT`, `EXPENSE`, fees, transfer fees, loan repayments, refunds, reversals, corrections, and category attribution.
2. Existing category model and category lifecycle (system categories, archival, rename, reclassification, any parent/child structure); verify how to query multiple category IDs for Activity filtering and transaction aggregation.
3. `MonthStartSetting` semantics and its relationship to the user-approved cycle endings: **24th** or **last calendar day**.
4. Planned Payments recurrence, due occurrences, partial settlement, reversal, overdue handling, and category attribution.
5. Loan installments represented in Planned Payments; they must not be fabricated a second time from the Loans module.
6. Goals `funding()` and allocation lifecycle; budget limits must not be recorded as Goals allocations.
7. FX conversion precedence (`transaction_conversions`, historical `RateBook`), available-currency states, and account-currency handling.
8. Local database migration patterns, version, foreign keys, indexes, backup/restore, Shorebird rollback policy, and privacy state.
9. Existing tabs (Month, Trends, Progress), More navigation, small-screen/dark-mode conventions, and repository invalidation mechanisms.

Document verified paths and any disagreements. Do not silently replace existing financial conventions.

## 2A. Codebase audit (26 Nov 2026, tunga 0.56.0, database version 32)

Checked against the code before Milestone 1. Where this differs from sections 3–13, this section wins.

### Tracker

| Milestone | What | Status |
|---|---|---|
| 1 | Audit, rules, migration | Done: audit, schema v33 and its tests; a version 32 backup from the main app restored into the test build `test-budget-1` on a phone (26 Nov 2026) |
| 2 | Calculation engine (`BudgetBook`) | Done: `lib/budgets/`, `ledger.budgets`, 36 tests (not released) |
| 3 | Budgets UI (More → Budgets) | Done: list, detail, form, Activity drill-down by several categories; in test build `test-budget-2` |
| 4 | Hardening and release | In progress: regression, performance, backup and database reads checked; waiting for sign-off to release |

### Answers to section 13

| # | Question | Finding | Decision |
|---|---|---|---|
| 1 | Cycle setting | `MonthStart` (`lib/insights/month_bounds.dart`) is the 1st or the 25th; `monthBounds()` gives `[from, until)` with local dates, and `namedMonth()` names a 25 Oct – 24 Nov cycle November. That's exactly "ends on the last day" or "ends on the 24th". The choice is kept in secure storage, not the database, so it isn't in backups, and changing it regroups all of Insights at once. | Budgets follow the setting the way Insights does, so their figures always agree. No "takes effect next cycle", no stored cycle dates. A cycle is named `YYYY-MM` by `namedMonth()`, which stays the same name whichever start is chosen. |
| 2 | Fees | `MoneyFigures` (`lib/insights/money_figures.dart`) keeps a payment's fee in the payment's category. Standalone fees (a transfer's, one read from a text) count under `feeLinesKey`, "Other fees", which isn't a category. | A budget's categories include their payments' fees. "Other fees" can't be budgeted in v1; it shows under Unbudgeted. |
| 3 | Categories | `categories` has `archived_at`; a category's ledger account kind says income or expense; membership is by ID, so renames are safe. Loan categories never count as Spent (`classify()`). | Only active expense categories can be added. Loan categories (`loan_repayment`, `loan_received`, `loan_lent`, `loan_collected`) are refused. Archived ones stay in history. |
| 4 | Linking plans | `planned_payments` has `id` and `category_id`; occurrences are `(plan_id, due_on)` with `planned_settlements` amounts, so outstanding amounts are known per occurrence. | `budget_plan_links(plan_id PK, budget_id)`: a plan is in one budget at a time, for all its occurrences. Only payment plans (not income) can be linked. |
| 5 | Unbudgeted essentials | Product call. | A completeness note, never an invented allowance. |
| 6 | Currencies | `MoneyFigures` carries each transaction's own conversion; `ReportedMoney` converts with the rate book and lists missing rates. | Reuse them. A budget with a missing rate shows as incomplete. |
| 7 | Membership history | Nothing exists. | Simplified (below): categories carry the cycles they cover. No per-cycle membership snapshots. |
| 8 | Activity drill-down | `ledger.activities()` takes one `categoryId`, with `from` and `until`. | Add `categoryIds`, a list, in Milestone 3. |

### Spent comes from one place

`MoneyFigures` turns each counted transaction into `MoneyPart`s with a `categoryKey`, after `classify()` has dealt with transfers, loans, refunds and reversals, and with fees attached to their payment. A budget's actual is the sum of Spent parts whose `categoryKey` is in its categories for the cycle's dates. A transaction has one category, so each part lands in at most one budget. No second classifier.

### Simplified data model (schema v33)

| Table | Holds |
|---|---|
| `budgets` | `id`, `name`, `currency`, `amount_minor` (the usual limit), `kind` (`ESSENTIAL`/`DISCRETIONARY`, default discretionary), `from_cycle`, `until_cycle` (exclusive; null while it repeats; the next cycle for a one-cycle budget; set when stopped), timestamps |
| `budget_categories` | `budget_id`, `category_id`, `from_cycle`, `until_cycle` (exclusive, null open). Moving a category ends one row and starts another, so earlier cycles keep their categories. |
| `budget_cycle_amounts` | `budget_id`, `cycle`, `amount_minor`: one cycle's limit, overriding the usual one ("Edit this cycle"). |
| `budget_plan_links` | `plan_id` (primary key), `budget_id`: a planned payment included in a budget. |

What the database can't enforce, `BudgetBook` checks inside each write's transaction:
- A category is in at most one budget for any cycle (no overlapping ranges across budgets).
- A budget has at least one category in every cycle it covers.
- Membership changes apply from the current cycle or a later one; past cycles are read-only.

Dropped from sections 8 and 11: `budget_cycle_categories` snapshots, per-cycle kind overrides, and membership edits for past cycles. Kind applies to the whole budget.

### Milestone 2 decisions

- Remaining is never below zero and never above the limit: when refunds in a cycle are bigger than its spending, spent is negative and remaining is the whole limit.
- A budget's currency is set when it's made and doesn't change.
- Stopping applies from the current cycle. A budget stopped in its first cycle, or before it started, is removed. Restoring in the cycle it stopped carries it on; restoring later makes a new budget like it from the current cycle, so the cycles in between stay without one.
- "Edit future cycles" for the limit (`setAmount`) writes the old limit onto each earlier cycle that had none of its own, so they keep it.
- A planned payment can be included only if it's a payment (not income, not a loan installment), active, in the budget's currency, and in one of its categories. If that stops being true, `essentialProtection()` lists it as unresolved and doesn't offset it.
- The Fees category, Uncategorized and the loan categories can't be in a budget.

### Milestone 4 checks (28 Nov 2026)

- Full suite passes; analyze and format clean on the pinned Flutter 3.47.8.
- Performance (`test/budgets/budget_performance_test.dart`): 10,950 payments over a year, 8 budgets. The list reads in about 105 ms, one budget in 67 ms, essential protection in 93 ms.
- Backup (`test/budgets/budget_backup_test.dart`): budgets, their per-cycle categories and limits, and included plans survive a backup and restore onto another key. On a phone, a version 32 backup restored into `test-budget-1`.
- Screens read the database on load and after changes, not in `build()`.
- `test-budget-2` used on a phone with real data: no problems found.

### Later

- A Budgets section on Insights → Month (up to 3 budgets, over ones first, and a link to all). Discussed 28 Nov 2026 and left for later; section 9 still keeps Insights unchanged.

### To spend

The budget↔plan links are built here; the deduction formula in section 10 is To spend's to implement and test.

## 3. Core budget definitions and category grouping

**Approved product rule:** A budget may be attached to **one category or multiple categories**. Both use the same entity and calculation engine. A *grouped budget* is one named spending limit shared by all attached categories; it does not create nested category records or separate limits.

Examples:

| Budget | Selected categories | One shared cycle limit |
|---|---|---:|
| Groceries | Groceries | RWF 100,000 |
| Food | Groceries, Restaurants | RWF 200,000 |
| Household | Utilities, Internet, Household expenses | RWF 150,000 |

These examples illustrate alternative configurations: **Groceries cannot simultaneously belong to both the Groceries and Food budgets in the same cycle.** The app must reject that conflict or ask the user to explicitly move the category, with a clear explanation of the consequence.

For each budget `b`, spending cycle `t`, and its effective set of expense categories `C(b,t)`:

- **Budget limit `B(b,t)`**: one user-defined limit in a single currency, covering all categories in `C(b,t)` together.
- **Actual `A(b,t)`**: the sum of net posted eligible ledger spending in cycle `t` **whose effective expense category is in `C(b,t)`**, including qualifying dated refunds/corrections, each contribution counted once. Convert into the budget currency with existing FX rules.
- **Remaining `R(b,t)`**: `max(0, B(b,t) - A(b,t))`.
- **Over budget `O(b,t)`**: `max(0, A(b,t) - B(b,t))`.
- **Used percentage**: `A(b,t) / B(b,t) × 100` when `B > 0`. Handle a zero limit and negative net actual explicitly; progress UI must not crash or fabricate a percentage.
- **Category breakdown**: optional informational subtotals by each category in `C(b,t)`, not additional budgets. Their sum must reconcile to `A(b,t)` under the same FX/completeness rules.
- **Essential**: only the **one remaining amount for the entire budget** contributes to the extra necessary-spending reserve for **To spend**, after permitted Planned Payment offsets.
- **Discretionary**: the one remaining limit guides flexible spending and is **not** subtracted again from Safe to Spend.

`R` is a **remaining limit**, not evidence of money in an account. A budget may have RWF 50,000 remaining while recorded spendable cash is zero. Neither category membership nor an essential label allocates or moves money.

### Category exclusivity and lifecycle

- Every effective budget has **at least one expense category**. The same category may be in **only one effective budget for a given cycle**, even if the budgets have different currencies or one is Essential and the other Discretionary.
- A category with no budget is **unbudgeted**; its posted spending remains visible in Activity/Insights and in a separate *Unbudgeted* summary. It is never silently assigned to another budget.
- Budget names are independent of category names (e.g., a budget named *Food* may include Groceries and Restaurants). Renaming a budget does not rename categories; renaming a category must not break ID-based membership.
- Adding/removing a category from a group changes the group's **one** aggregate, not its limit, unless the user also edits the limit. Warn that the displayed actual/remaining figures for the selected cycle will change.
- Never auto-merge or auto-split budgets because category names resemble one another. Archived categories must remain resolvable for historical periods; do not allow adding an archived/ineligible category to a new active assignment without an explicitly supported rule.
- Default a new budget to **Discretionary**, with an explicit user choice for Essential. All selected categories share that one classification; users requiring different classifications should put those categories in different budgets.
- Include Fees as a category only if the shared ledger classifier can consistently attribute fee lines exactly once; otherwise defer fee budgeting and keep Fees in Insights.

Actuals must retain the financial definition of `Spent` from Activity/Insights. Loan principal is not consumption spending; loan installments are managed as Planned Payments. Loan payouts and own-account transfers are not ordinary spending; fee lines can be spending where the classifier supports them.

## 4. Spending-cycle contract

Budget cycles follow the user-chosen planning cycle, **not** income dates and not necessarily Insights' calendar-month reporting:

- End **24th**: 25th of the preceding month through 24th of the current month (both inclusive).
- End **last day**: 1st through 28th/29th/30th/31st as applicable.

**Important:** inspect `MonthStartSetting`; its name may indicate the start of the cycle, not the end. Reuse its implementation only when these semantics actually match. If needed, introduce a small mapping/change with migration and explicit user-facing wording. Do not reinterpret historical settings silently.

Represent intervals internally as `[cycleStartInclusive, nextCycleStartExclusive)`, using one established local-date helper and correct UTC timestamp boundaries. Handle leap years, year rollover, travelers' timezones, and timestamps near midnight consistently with Activity. A change to cycle preference should normally become effective **next cycle**; existing budgets and historical totals retain their original cycle boundaries. Document any user-approved migration rule for changing an active cycle.

Recurring budget templates create/default future cycles; editing one cycle must not silently alter past cycles. Differentiate **Edit this cycle** from **Edit future cycles** for **both the limit and the category membership**. A future-membership change must have a clear effective cycle; previously finalized cycles retain their membership snapshot unless the user deliberately edits that cycle.

## 5. Relationship with Activities / Ledger

Budget actuals must be produced by shared, testable aggregation/repository functions. Every result must be traceable to contributing transactions and fee lines.

- A posted purchase contributes **once** to the one effective budget containing its recorded expense category, whether that budget has one category or several. Never add the same transaction both to a grouped budget and a separate category budget.
- A settled Planned Payment already creates/links a real ledger transaction; that posted transaction counts once toward the applicable category budget, not once as "planned" and again as "actual".
- Pending, failed, cancelled, and unposted payments do not increase actual spending.
- Refunds/reversals follow the existing ledger semantics and affect actuals in their own recorded period, not by retroactively erasing a previous month's genuine spending.
- Reclassifying an old transaction updates its historical budget actuals and triggers invalidation using the **category membership effective for that historical cycle**; the budget limit and category membership snapshot for that cycle remain stable.
- Uncategorised eligible spending is shown as **Uncategorised**; categorized spending not assigned to any active budget appears as **Unbudgeted**. Neither is silently included within essential budgets or missing from spend summaries.
- If a transaction spans currencies, use the ledger's recorded historical rate first and the appropriate historical RateBook rate second. Missing required rates make that affected budget metric **incomplete/unavailable**, not a falsely precise lower amount.

Decide how already-supported split transactions and fees are represented by inspecting existing models. Never invent split allocation or duplicate a fee. If the current ledger cannot safely attribute a fee to a budget category, document that limitation explicitly.

## 6. Planned Payments overlap: mandatory safety rule

A budget can include spending already represented by one or more Planned Payments. This must never lead to an additional full deduction in future **To spend**.

### Explicit relationship

Use stable references between the **budget ID** (not an individual category association) and the relevant `planned_payment_id` (plus correct occurrence identity for period aggregation). Do **not** equate records based only on matching amount, date, payee, description, or category. Merely having a category that belongs to the budget group is insufficient to prove the budget covers that obligation. One grouped budget may explicitly include several relevant Planned Payments. An offset is permitted only where the plan occurrence and its actual settlement/category attribution can be reconciled to the budget’s covered categories; otherwise leave it as an unresolved overlap and protect conservatively.

The budget detail screen may offer **"Included planned payments"** and let the user select relevant plans. The UI explains: "This budget includes these commitments; they will be protected once, not twice." Ensure a planned payment is associated with **at most one covering budget per cycle** (whether single-category or grouped), unless an explicitly supported allocation/split scheme is introduced later. Category membership alone must never create a coverage link.

### Reserve calculation for future To spend

Within a **single currency** and the remaining part of the active cycle, define:

- `P_all`: total unpaid, eligible Planned Payment occurrences due by cycle end, **plus overdue**, counted once, including loan installment plans.
- `R_essential(b) = max(0, budgetLimit(b) - eligibleActualSpendingAcrossAllMemberCategories(b) this cycle)` (one remainder per essential budget).
- `P_linked(b)`: sum of outstanding, eligible unpaid occurrences **explicitly linked** as included in essential budget `b` in the relevant protection window, counted once per occurrence; the plan amount may be attributed to only one budget.
- `ExtraEssential(b) = max(0, R_essential(b) - P_linked(b))` (apply the offset **once at the grouped-budget level**, not independently for each member category).

The protected amount is `P_all + sum(ExtraEssential(b))`, **not** `P_all + sum(R_essential(b))` for covered commitments. Count each budget once, regardless of how many categories it includes. If no verified link exists, `P_linked(b) = 0`: both protections remain, conservatively, with an explanation that some commitments may overlap.

**Single-category example:** Essential Housing budget 150,000; no spending yet; explicitly included unpaid rent plan 150,000. Protect **150,000**, not 300,000. After a 50,000 settlement, assume posted eligible spending is 50,000 and remaining rent obligation 100,000. Protect 100,000 in total, because `R_essential=100,000` and `ExtraEssential=0`; the 50,000 payment is already reflected in today's account balance. If the budget is 180,000, additionally protect 30,000 for other housing essentials.

**Grouped example:** Essential Household budget 200,000 covers Utilities and Internet. The grouped budget has 20,000 posted eligible spending and two explicitly included unpaid plans: electricity 70,000 and internet 40,000. Its remaining limit is 180,000; linked outstanding commitments are 110,000; **extra** essential protection is 70,000. Since the 110,000 plans are already included once in `P_all`, total protection attributable to these overlapping commitments and this budget is **180,000**, not 290,000. Never run an extra reserve calculation separately for Utilities and Internet.

If a linked plan and budget have incompatible currencies, absent conversion rates, category mismatches, or unclear settlement attribution, **do not offset with guessed amounts**. Present a conservative result and mark the overlap as unresolved. For partial settlements, reversals, skipped occurrences, and overdue periods, use each occurrence's current outstanding value and the real posted transaction amount. Never infer financial coverage from status labels alone.

For a *discretionary* budget, do **not** reserve its remaining amount; its linked Planned Payment still appears in `P_all` as an obligation.

### Goals + Planned Payments overlap

A payment intended to be funded from Goals money may overlap with reserved allocations. The linkage remains a separate unresolved To spend contract. This budget project must not assume or invent a Goal-to-plan link. Until verified explicit links exist, retain the conservative combined protection and communicate possible over-reservation. Budget-plan links do **not** automatically prove a Goal-plan relationship.

## 7. Multi-currency policy

Each budget—including a grouped budget—has **one denomination currency**. All member-category actuals convert into that one currency when needed. Enforce **at most one effective budget assignment per category per cycle across all currencies** so no expense is silently applied to multiple budgets. Convert posted eligible transactions into that budget currency only using established historical rate rules. Calculate and present budget actuals/remaining in budget currency, and show missing-rate states clearly.

For future To spend, protect money and obligations **per currency first**. Do not sum USD and RWF as if they were interchangeable available cash. A converted consolidated view may be shown only as clearly labelled reference information with complete reliable rates; cross-currency availability to pay a specific obligation is not guaranteed by a displayed conversion.

## 8. Proposed data model (subject to code audit)

Use the project's existing SQL naming, integer minor-unit convention, ID types, versioned migrations, and timestamp standards. Budget/category membership is **many-to-many across time**, but **exclusive per category within a given cycle**.

1. **`budget_definitions`**: `id`, `name`, `currency`, `default_amount_minor`, `type` (`ESSENTIAL`/`DISCRETIONARY`), `status`, `effective_from_cycle`, `effective_until_cycle`, timestamps. **No single `category_id` column**: a budget's member categories live in a relationship table.
2. **`budget_categories`**: `budget_id`, `category_id`, `effective_from_cycle`, `effective_until_cycle` (or an equivalent versioned future-template representation), timestamps. Each budget can have ≥1 member category. Validate expense-category eligibility.
3. **`budget_cycle_overrides`**: `id`, `budget_id`, `cycle_start`, `cycle_end_exclusive`, optional overridden amount/type, and a flag/version if a custom category-membership snapshot is used, timestamps. A single-cycle edit must not mutate the recurring template for other cycles.
4. **`budget_cycle_categories`** (or an equivalent persisted snapshot/override mechanism): `budget_id`, `cycle_start`, `category_id`. Store an explicit per-cycle category membership **when a cycle is instantiated/finalized or its membership is edited**. Read historical membership deterministically even after future-template edits. The repository must define whether a cycle uses a snapshot or the effective template and avoid mixed reads. Do not require materializing every possible future cycle.
5. **`budget_plan_links`**: `budget_id`, `planned_payment_id`, effective cycle/date range if needed, timestamps, with validation preventing one plan from being covered by multiple budgets in the same cycle. This is an **inclusion relationship**, not a transaction or settlement. It links to the budget as a whole, not a particular member category.

A simpler equivalent schema may be chosen after the code audit if it guarantees **all** these invariants:

- No effective budget with zero categories; at most one budget membership for each category in any cycle, independent of currency. Apply transactional validation for overlapping effective ranges and cycle snapshots. **A unique `(budget_id, category_id)` key alone is not sufficient** to prevent the same category being assigned to two budgets; SQLite uniqueness alone also cannot express overlapping date ranges without additional logic.
- A transaction's effective category identifies **one** budget at most for the cycle in which the transaction occurred.
- Changes to future default membership do not rewrite past cycle membership or its actual-spending attribution. User-requested edits of a historical/active cycle are explicit and auditable.
- Editing grouped membership is atomic; adding categories from another budget requires explicit removal/move and validation in one transaction. Concurrency or retries must not produce duplicate assignments.
- Stop/restore/archive cannot create overlapping effective memberships. Category archival does not orphan historical membership. Retain category and plan identifiers safely according to existing deletion behavior.
- Monetary actuals always come from the ledger; do not persist duplicate financial transactions or non-invalidatable actual-spend totals.

Verify the next schema version against the live repository, migration and backup/restore behavior, foreign keys, indexes on category and effective-cycle lookup, and the older-app version gate. Any required schema migration ships in a **full application release**, never a Shorebird-only patch.

## 9. UX / flows

**Navigation:** `More → Budgets`. Do not add another bottom-nav tab. Keep current Insights `Month`, `Trends`, and `Progress` untouched; **To spend** is a later feature.

### Budgets list

- Current cycle label and previous/next cycle navigation, with appropriate no-future-entry treatment.
- Total configured **budget limits** (not per-category limits), net spent, remaining, and overspent. Count each grouped budget **once**, even if it covers several categories; these are limits, not funds on hand.
- Separate Essential and Discretionary grouping/filters.
- **Budget rows**: budget name, selected-category count or short list, one shared limit, actual, remaining/over, progress bar, and number of linked Planned Payments. Expand or open a group for member-category breakdowns without repeating the group's limit.
- Distinct **Uncategorised** and **Unbudgeted categories** spending summaries, with prompts to assign unbudgeted categories to an existing group or create a new budget.
- Empty state explaining budgeting and a primary **Create budget** action.

### Create / Edit budget

- Budget **name** and **one or more expense categories** selected from existing category IDs. A single selection is an individual budget; multiple selections create a grouped budget with **one shared limit**.
- Multi-select categories with selected chips and clear validation. Show categories already used by another effective budget as unavailable or offer an explicit **Move to this budget** confirmation; never silently steal assignments.
- Require at least one category. Prevent duplicate selections and conflicts across active budgets, regardless of their currencies.
- Limit and single currency.
- Essential or Discretionary designation with a short description.
- Repeats each cycle by default or one cycle only.
- Optional **Included planned payments** selector with an explanation of overlap.
- Separate **Edit this cycle** and **Edit future cycles** actions for amount, type **and category membership**. Preview how a membership change affects actual spending for the selected cycle; future edits must not rewrite historical category groups.

### Budget details

- One limit, summed actual, remaining/overspent, and progress for the **whole group**; this-cycle transactions and linked planned commitments.
- A per-category breakdown for the group's members. Breakdown amounts are components of the group total, **not additional limits or deductions**.
- Drill through to Activity filtered to **all group category IDs and the exact cycle date range**. If Activity supports only one category, document and add a minimal multi-category filter/query path, or navigate to a dedicated filtered transaction list—never show a misleading single-category subset.
- Explain incomplete totals, missing FX, late-added budgets and cycle changes.
- Under- or over-budget indicators are neutral and non-punitive; no transaction blocking.

**Visual/privacy:** tunga flat Material, solid green accent, dark mode, small phone/large type support. Respect the current privacy eye for all money amounts, including charts and accessibility semantics. As with Goals, percentages may remain visible when amounts are hidden. Use words/icons in addition to colors. Never announce an amount through assistive text when masked.

## 10. Integration contract for To spend (not implemented now)

To spend will eventually compute, **per currency**:

`RecordedEligibleSpendableBalances`
`− BackedGoalReservationsFromThoseSameAccounts`
`− OutstandingCommitmentsDueByCycleEndAndOverdue`
`− Sum(ExtraRemainingEssentialBudgetsAfterVerifiedPlanOffsets)`
`− UserConfiguredSafetyCushion`
`= RawFlexibleBalance`

Show `max(0, RawFlexibleBalance)` as an indicative available-to-spend amount **alongside any negative shortfall**. The daily guide divides a positive flexible amount by remaining **calendar days including today** until the chosen cycle end (24th or actual month end), not until the next payday. Expected income is excluded until posted and reflected in balances.

Grouped essential budgets contribute **one reserve each**, never one per member category. A category must not produce two essential-reserve deductions by appearing in multiple budget groups. Budgets should **replace**, not stack on top of, a separate essential spending allowance. An absent essential budget must not be silently treated as proof that essential needs have been fully covered. Provide an **incomplete-plan** explanation and prompts to configure missing necessities. Discretionary budget remainders are not deducted again. If a user has already recorded an expense, the current account balance reflects it; only the *remaining* budget/obligation is protected. Never call this an exact guarantee of affordability.

The optional Goal-funded planned-payment overlap is a distinct future decision and cannot be resolved by budget-to-plan links alone.

## 11. Implementation milestones

### Milestone 1 — Audit, rules, and migration

- Verify all assumptions and document code references, especially `MonthStartSetting`, financial classification, plan settlement, and category lifecycle.
- Finalize budget definitions, **grouped-category membership/history**, exclusivity validation, and explicit Planned Payment inclusion schema.
- Implement versioned local migration with indexes, foreign keys, constraints, historical-cycle stability, backup and restore checks.
- Ship any schema change in a **full application release**, not a Shorebird-only patch. Never automatically publish.

**Gate:** Migration from an actual previous-version database passes; old backup restores into new version; no ledger/account/Goals entries modified.

### Milestone 2 — Budget calculation engine

- Budget CRUD with **one/multiple category selection**, effective-cycle membership snapshots/overrides, and atomic exclusivity validation.
- Shared actual-spending aggregations for arbitrary cycle and **sets of category IDs**, with per-category breakdown, FX and refunds/reversal handling; each posted transaction contributes to at most one budget.
- Explicit budget↔plan link management at **group level**; one essential remainder per grouped budget and a verified-overlap deduction API.
- Testable summary models: planned, actual, remaining, overspent, completeness/error, contributing transactions.

**Gate:** Exact financial reconciliation with shared Activity classification for equivalent periods, no fabricated cash movements, and proof of no commitment double-counting in verified-link tests.

### Milestone 3 — Budgets UI

- More → Budgets list and empty state; **individual/grouped budget** detail; multi-category create/edit and conflict/move confirmation; plan inclusion selector; this-cycle vs future edits.
- Correct **multi-category, cycle-scoped** filter navigation to Activity, privacy, localization, dark mode, text scale and small-screen behavior.
- Data-refresh/invalidation from transactions, categories, planned-payment settlements, FX updates, and cycle settings.

**Gate:** All primary workflows operable on real local data and no blocking or misleading financial amounts.

### Milestone 4 — Integration hardening and release

- Full regression of Activity, Insights, Goals, Loans, Planned Payments.
- Benchmarks on realistic transaction history; indexed queries, batch aggregates, no DB reads in widget `build()`; avoid unbounded redraws.
- Migration/restore/device tests and release notes documenting an irreversible DB upgrade.
- Final checklist and explicit sign-off before publishing.

**Gate:** Automated suites, static analysis, accessibility/privacy review and database compatibility checks pass or are explicitly reported as incomplete; do not declare done otherwise.

## 12. Essential acceptance tests

**Budget arithmetic and lifecycle**

- Budget created with no spending; normal spending; exactly at limit; over limit; zero budget; negative net actual due to refund.
- One-category budget and grouped budget (2+ categories); one shared limit; total equals member-category actuals; grouped budget counted once in list totals and essential reserves.
- Group creation, add/remove/move category, at least-one-category validation, duplicate category rejection, category assigned to another budget (same or different currency/type), atomic multi-category edits.
- Budget default carried into new cycle, one-cycle **membership and amount** override, edit-current versus edit-future, archive/restore without historical limit or membership drift.
- Recategorizing an old expense recomputes against **the old cycle's effective category membership**; archived/renamed categories remain in history; uncategorized and unbudgeted expenses remain visible; same expense never charged against two budgets.

**Ledger and fees**

- Payment/expense, own transfer, transfer fee, provider fee, loan payment, loan payout, opening balance, reconciliation adjustment, failed payment, partial refund, full reversal, backdated transaction.
- Reconciliation with Insights `Spent` under the same period/classification; no new ledger transactions when editing a budget.

**Planned Payments**

- Rent plan 150,000 included in essential Housing budget 150,000 → protects 150,000, not 300,000.
- Rent plan included in Housing budget 180,000 → protects 180,000 while unpaid.
- **Grouped Household** budget (Utilities + Internet), limit 200,000, eligible actual 20,000, linked remaining plans 110,000 → total protected from the linked plans and budget is 180,000, not 290,000; offset only once at budget level.
- A plan explicitly included in one grouped budget cannot simultaneously offset a second budget; matching category alone never creates an offset.
- Partial payment 50,000 reduces both recorded balance and remaining obligation/eligible actual without an extra deduction.
- Unlinked rent plan and budget → conservative protection and clear overlap warning; never guessing by category or amount.
- Recurring plan, loan installment, skipped occurrence, reversal, overdue obligation, multiple plans and identical amounts, incorrect category linkage, plan archived, different currencies.

**Currencies and cycles**

- Same-currency and converted posted expenses; stored FX versus historical RateBook; missing rate; RWF and USD separate; FX rounding.
- End-on-24 cycle, calendar month, February leap/non-leap, 30/31 days, year boundaries, midnight, timezone change.
- Mid-cycle preference change with no silent historical rewrite.

**UI, integrity and release**

- Grouped budget displays one card/limit, member-category breakdown and accurate shared progress; multi-select screen handles empty/duplicate/conflicting assignments, editing and moving categories.
- Activity drilldown includes transactions from all member categories and respects selected cycle dates.
- Privacy eye hides values in widgets, chart labels, screen reader text; percentages may remain.
- Small screens/large fonts/dark mode; clear missing-budget/missing-rate states.
- Old DB upgrade, older backup restore, foreign keys, cascading restrictions; old app refuses upgraded DB as documented; no Shorebird-patch schema rollout.
- Performance on large on-device ledgers; queries do not run inside `build()` and aggregates invalidate after edits.

## 13. Open decisions / verify before coding

1. **Cycle setting mapping:** Does the actual `MonthStartSetting` implementation match user-selected cycle endings? If not, what is the safest migration/UI adjustment?
2. **Fee budgeting:** Can posted `FEE` lines be attributed to a stable expense category without duplicating `Spent`? If not, explicitly defer a Fees budget.
3. **Category lifecycle:** Are changes/archives supported and are income/expense categories distinguished reliably?
4. **Linking semantics:** Can Planned Payments be included in one **individual or grouped budget** using existing plan IDs and settlement information, with correct per-occurrence currency and category handling? If not, specify the smallest extra data model/query support.
5. **Unbudgeted essentials:** Should the UI display a general completeness warning (recommended MVP) rather than inventing an allowance or falsely advertising all essentials as covered?
6. **Cross-currency reporting:** What conversions are currently supported reliably when one grouped budget contains member-category transactions in different currencies, and which totals must be marked unavailable?
7. **Category membership history:** Confirm how effective-cycle membership and one-cycle overrides should be persisted under the existing database patterns, without retrospective rewrites.
8. **Activity deep link:** Can Activity filter by several category IDs over an arbitrary spending cycle? If not, implement the smallest reliable filter mechanism.

All eight questions require a code audit or a narrow product decision. Do not make unverifiable assumptions or block the core feature by adding unrelated integrations.

## 14. Definition of done

Budgeting is ready to ship only when:

- A user can set and review a **single-category or multi-category grouped budget** for the correct spending cycle, sharing one limit across its categories.
- Grouped and individual budget actuals match tunga's ledger/Insights rules, including corrections and missing-rate handling; no category/transaction is counted under two budgets for the same cycle.
- Essential/discretionary classification applies once to the entire budget, remains transparent and configurable, and produces **one essential protection amount per budget**.
- An explicitly included Planned Payment is never doubly protected, including when its category belongs to a multi-category budget, in the provided To spend calculation contract.
- No budget operation alters real balances, Goals allocations, or Planned Payments settlements.
- Device-first database migration, backup/restore, privacy, accessibility, tests and full-release compatibility are validated.
- Future To spend can consume reliable budget figures without building a parallel financial classifier or guessing overlaps.

**Implementation order:** Budgeting → To spend → Advisory. Goals and Loans continue to own their respective records.
