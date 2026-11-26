# tunga — To spend / Safe to Spend Implementation Plan

**Status:** Approved, with the audit in section 2A. Milestones 1–3 done on branch `to-spend`; in test build `test-tospend-1` only.  
**Product location:** Insights → **To spend** (alongside Month, Trends and Progress, subject to verifying current navigation)  
**Primary outcome:** Explain how much recorded money is left for **flexible spending** after protecting known obligations, backed Savings Goal allocations, the remaining portions of **Essential** budgets, and a configurable safety cushion.  
**Upstream dependency:** Category Budgeting (including grouped budgets and budget↔Planned Payment links) is reported as implemented. Savings Goals, Debt Goals, Loans and Planned Payments already exist. Verify *current* repository behavior; this plan is not a claim that the live code has been audited.  
**Out of scope:** Implementing an income forecast, a second ledger, an envelope budget, automatic transfers or a repayment scheduler.

## 1. Product intent and scope

To spend answers two questions:

1. **Safe to Spend:** Based on recorded money and known commitments, what is left for discretionary spending over the rest of this spending cycle?
2. **Daily Spending Guide:** If that amount is spread evenly over the calendar days remaining **including today**, what is the indicative daily pace?

It is **guidance, not a bank-verified available balance, guaranteed affordability, credit limit, authorization check, or instruction to spend**. User actions in Pay and Activities must not be blocked by this calculation. Display a breakdown, assumptions and meaningful warnings.

### Included in the MVP

- Per-currency Safe to Spend, shortfall and Daily Spending Guide.
- Current recorded eligible account balances, with freshness/completeness indication.
- Backed Savings Goal allocations from the same eligible accounts.
- Unpaid and partially unpaid Planned Payment occurrences due through the end of the cycle, including overdue items and loan installments represented as plans.
- Remaining **Essential** budget amounts, with verified links to unpaid Planned Payments offset once **at the whole-budget level**. Both single-category and grouped budgets work identically.
- User-configurable fixed safety cushion per currency.
- Configured-versus-incomplete planning state; transparent calculation and drill-throughs.
- Spending cycle ending on the **24th** or the **last calendar day**, per the user's existing cycle preference (after checking actual setting semantics).
- Local-only calculation, existing balance privacy, accessibility, cache invalidation and automated tests.

### Explicitly deferred

- Future or expected income as spendable money; next-payday-based horizons; forecasts and predictive income estimation.
- Automatic determination of essential budgets from historical spending; auto-budgeting; unused-limit rollovers.
- A new manual Essential Spending Allowance **on top of** Budgets.
- Automatic identification of overlapping commitments from matching dates, categories, amounts or payees.
- Automatic Goal↔Planned Payment financial-offset links; user-funded bank transfers; spending-blocking rules.
- A separate daily budget ledger, a guaranteed daily cap, AI advice, new debts or repayment calculations.

## 2. Audit existing code and record the contracts

Before implementation, inspect the actual versions of these components and document file paths, function signatures and observed semantics:

| Source | Required contract / verification |
|---|---|
| Account ledger and `balanceOf` | Recorded balances per currency; handling of negatives, archived accounts and `include_in_net_worth`; never conflate recorded and externally verified money. |
| `spendableTypes` in `lib/insights/still_due.dart` | Reuse or centralize account eligibility: **BANK, MOBILE_WALLET, CASH, PREPAID_CARD** only, active and included in net worth. Savings and all other account types excluded. |
| `ledger.goals.funding()` / `lib/goals/goal_book.dart` | Aggregate backed reservations per *source account*, underfunding and release/use semantics; never use nominal reservations in place of backed amounts. |
| Budget engine (already shipped, per project report) | Cycle-effective budget limits, grouped category membership, actual spending, essential/discretionary type, remaining balance, explicit plan associations and verified overlap calculations. |
| Planned Payments and existing `stillDue()` | Outstanding by *occurrence* with due date, partial settlements, reversals, pauses, skips, cancellation and historical/overdue rules. Existing month-based Insights query is not necessarily cycle-based. |
| Loans | Loan installment plans are Planned Payments. Do **not** add `loans.installment_minor` or Debt Goal targets as another unpaid commitment. |
| `MonthStartSetting` / cycle utilities | Confirm storage and UI semantics. A setting called “Month starts on” may not directly mean “cycle ends on.” Reuse the **Budgeting** cycle resolver after verification. |
| Activity / Insights financial classifier | Posted expenses, fees, transfers, loan payments, refunds and reversals. Do not build a separate financial classifier. |
| `RateBook`, `transaction_conversions`, `consolidate()` | Historical conversion for posted actuals, current/planning-date valuation for obligations, rounding, missing-rate states. |
| Navigation, privacy and notifications | Existing Month/Trends/Progress tabs, visibility eye, update events, DB version and Shorebird release constraints. |

If the deployed Budgeting feature deviates from the earlier plan, write down the actual contract and adjust this plan *before* changing calculations. Avoid introducing a parallel aggregation engine.

## 2A. Codebase audit (28 Nov 2026, tunga 0.57.0, database version 33)

Checked against the code before Milestone 1. Where this differs from the rest of the plan, this section wins.

### Tracker

| Milestone | What | Status |
|---|---|---|
| 0 | Codebase confirmation | Done: this section |
| 1 | Calculation (`loadToSpend`) and tests | Done: `lib/insights/to_spend.dart`, `lib/insights/safety_cushions.dart`, 22 tests |
| 2 | Cushion setting and readiness states | Done: cushion dialog from the tab; every issue shown as a note with a link |
| 3 | To spend tab | Done: Insights → To spend; in test build `test-tospend-1` |
| 4 | Regression, performance, release | Checks done; waiting for sign-off to release as a Shorebird patch on 0.57.0 |

### Answers to section 15

| # | Question | Finding |
|---|---|---|
| 1 | Per-budget linked outstanding | `ledger.budgets.essentialProtection()` gives each essential budget's remainder, its matching linked outstanding and its extra. Changed in Milestone 1: a linked plan that no longer matches (archived, other currency, category left the budget) loses only its own offset; the others still offset. |
| 2 | Cycle | `MonthStart` is the 1st or the 25th: cycles ending on the last day or on the 24th. Budgets resolve them with `BudgetCycles`, which To spend reuses. `stillDue()` isn't calendar-month: it follows the same setting. |
| 3 | Goal backing | `goals.funding()` gives `AccountFunding.backedMinor` per account: reserved, capped at a positive balance, zero for archived or left-out accounts. To spend sums it over the accounts it counts, so savings accounts never reduce it. |
| 4 | Plan settlements | `planned_settlements` records each settling transaction and amount; the transaction's category decides whether a budget counts it. A settlement outside the budget's categories makes To spend more cautious, never less. |
| 5 | Incomplete states | Missing rates are tracked per budget (`missingRates`). There's no balance-staleness model; left out of the first version. |
| 6 | Cushion storage | `app_settings` (encrypted, in backups): `to_spend.cushion.<CUR>`. No row is "not set"; `0` is set to zero. No migration, so To spend can ship as a Shorebird patch. |
| 7 | Fourth Insights tab | Tabs come from `InsightsTab` (`lib/insights/insights_tabs.dart`); To spend is one more. Check four labels at 2× text on 320 px. |
| 8 | Goal↔plan links | None. Both stay set aside, with a note (`ToSpendIssue.goalsAndPlans`). |

### How each term is computed (`loadToSpend`)

| Term | Source |
|---|---|
| `E` recorded | Active accounts of `spendableTypes` counted in net worth, below zero included, per currency |
| `G` goals | Sum of `backedMinor` over those accounts |
| `P` commitments | `plans.paymentsOpenUpTo(cycle end)`: overdue (before `plans.today`) and due, each occurrence once, what's left on it; loan installments as their plans; income plans (salary, money lent) never |
| `B` essential | Sum of `extraMinor` over `essentialProtection()`, once per budget |
| `C` cushion | `ledger.cushions` |
| `D` days left | Cycle days less the day of the cycle today, plus one |
| Daily | Spendable ÷ days left, rounded down |

Result states: `flexibleMinor` is null (unavailable) when an essential budget needs a rate. `isProvisional` when the cushion isn't set or there's no essential budget. Issues: `missingCushion`, `noEssentialBudgets`, `missingRates`, `possibleOverlap`, `underfundedGoals`, `goalsAndPlans`, `negativeBalance`.

### Changes after trying it on a phone (test-tospend-2)

- The tab shows only the figure (Safe to spend or Short, "Provisional" when it is), about how much a day, a Set safety cushion button while none is set, and How it adds up as plain lines. Every explanation is in How it's worked out at the bottom.
- No essential budgets list and no notes section on the tab. The issues are still worked out (`ToSpendFigures.issues`) for later use.

### Milestone 4 checks (28 Nov 2026)

- Full suite passes; analyze and format clean on the pinned Flutter 3.47.8.
- Performance: on 10,950 payments over a year with 8 budgets, `loadToSpend` takes about 87 ms (`test/budgets/budget_performance_test.dart`).
- Backup: safety cushions, zero included, survive backup and restore (`test/budgets/budget_backup_test.dart`).
- Since v0.57.0 only Dart code changed (no schema, native code or assets), so it can ship as a Shorebird patch.
- `test-tospend-2` used on a phone with real data: looks good.

### Left out of the first version

- Balance staleness, and a consolidated RWF figure across currencies.
- Recalculating on every change: To spend is worked out when the tab opens or is returned to, as Insights is (about 100 ms on a year of heavy use, per the budgets benchmark).

## 3. Cycle and date rules

Use the **same cycle resolver as Budgets**, not an independent month picker:

| User-approved end date | Current cycle example | Interpretation |
|---|---|---|
| 24th | 25 October–24 November | 25th of preceding month through 24th of current month, inclusive |
| Last day | 1–30 November | 1st through actual month end (28/29/30/31) |

**Important:** Confirm whether the existing `MonthStartSetting` already maps to the intended end date. If the setting represents a different interval, do **not** silently reinterpret user preferences or historical budgets. Reuse the implemented Budgeting semantics once verified, or document the smallest explicit settings adjustment and migration.

Implementation contract:

- Store/query a cycle as `[startLocalInclusive, nextCycleStartLocalExclusive)` using the same local-calendar and UTC-boundary conversions as the Budgeting module.
- `today` is a local calendar date derived consistently from the device's established date convention; the daily denominator is the number of calendar dates from **today through cycle end inclusive**. Minimum denominator is 1 for a valid active cycle.
- **To spend shows the active cycle only in MVP.** Do not imply that a reconstructed historical Safe to Spend reflects historical balances without a reliable balance snapshot model. Links to historical Budgets/Insights may remain available independently.
- Recompute at a new local day and cycle rollover, and on changes to the cycle setting; preserve the Budgeting module's effective-cycle membership and historical boundaries.
- Do not use next salary date. **Expected income and expected loan repayments receivable are excluded** until posted to an eligible account.

## 4. Financial definitions and the canonical formula

Compute per currency `c`. Do not sum mixed currencies as if instantly interchangeable.

| Symbol | Definition |
|---|---|
| `E_c` | Sum of **current recorded** ledger balances of eligible active accounts included in net worth, in currency `c`. Include any recorded negative eligible balance rather than silently discarding it; show warnings where relevant. |
| `G_c` | Total **backed** Savings Goal reservations attributable to those exact eligible accounts, computed per account and capped by its available backing. Do not subtract allocations from excluded SAVINGS accounts. |
| `P_c` | Total outstanding unpaid Planned Payment occurrences due on/before cycle end **plus unpaid overdue occurrences**, including loan installment plans **once**. Ignore skipped/cancelled occurrences under existing settlement rules. |
| `B_c` | Sum of additional protection required for **Essential** budgets, each counted once, *after* verified Planned Payment offsets, and after this cycle's eligible posted actual spending. |
| `C_c` | User-configured, non-negative fixed safety cushion for currency `c`. Not a Goal allocation, budget limit or transaction. |
| `F_c` | Raw flexible funds: `E_c − G_c − P_c − B_c − C_c`. |
| `S_c` | Displayed non-negative spending amount: `max(0, F_c)` when sufficiently complete to calculate. |
| `H_c` | Shortfall: `max(0, −F_c)`; display separately and prominently when positive. |
| `D` | Remaining calendar days, inclusive of today, until the active cycle end. |
| `Daily_c` | Suggested daily pace: `S_c / D` (display rounded **down** to a usable currency increment to avoid overstating spendable money). |

No expected income line appears in `E_c`. Real completed spending and income already change `E_c`, so **never subtract actual expenses or add actual income again** as a separate term. The same applies to real transfers among eligible accounts in the same currency: they should not create or destroy spendable funds. A real transfer to an ineligible account legitimately reduces `E_c`; any Goal reservation adjustment must follow the actual Goals ledger/allocation behavior.

`P_c`, `B_c` and `C_c` protect **intentions and obligations**; they are not debits from the ledger. `G_c` protects allocated money already contained within eligible balances, not a new asset or expense.

If a required currency conversion or source figure is unavailable, display an **incomplete/unavailable** state, not a numerically understated “safe” amount. The summary should include component provenance and which data were missing.

### Reconciliation invariant

Every relevant posted ledger entry must affect `E_c` exactly through the existing account balance calculation; plan settlement reduces `P_c`, budget actual increases and reduces `B_c` appropriately, and Goal use/release adjusts `G_c` under Goals rules. A completed payment must **not** be subtracted from `E_c` again.

## 5. Account eligibility and Goal backing

- Eligible source account types: **BANK, MOBILE_WALLET, CASH, PREPAID_CARD** only, if active and included in net worth. Keep SAVINGS excluded even though SAVINGS may be eligible for Goals allocations.
- Calculate `G_c` **from account-level funding**. For each eligible account `a`, use the amount actually backed by that account, not the sum of all nominal allocations if the account is underfunded. Never count the same funding twice across Goals.
- An allocation from an excluded account contributes **zero to this deduction** because its balance was never included in `E_c`; still show it in Goals, not as spendable money.
- If a shared account is underfunded, use the funding API's account-level backed total and show an **underfunded Goal** warning. Do not arbitrarily choose which Goal loses backing; don't use per-Goal uncertainty ranges as additive amounts.
- Real Goal use may link a transaction and release its allocation. These are separate records; `E_c` must reflect the transaction and `G_c` must reflect remaining backing. Do not double subtract “used” money.
- Debt Goals express payoff objectives, **not reserved spendable balances**. Do not subtract Debt Goal targets or extra Snowball intentions as cash commitments. Count any installment only through its real Planned Payment occurrence.
- An archived account or one excluded from net worth cannot fund a To spend reservation. Existing Goals allocation records stay intact for Goals history, but are not deducted from excluded account balances.

## 6. Cycle-based commitments: Planned Payments, recurrence and loans

Create or reuse a query conceptually equivalent to:

`outstandingObligations(asOf: now, dueThrough: cycleEndInclusive, includeOverdue: true)`

Return stable occurrence identity, source plan, currency, original due date, expected amount, net valid settlement amount, outstanding amount, eligible status, and data-quality/completeness markers.

Rules:

1. Include every currently unpaid or partially paid occurrence due **through cycle end**, plus overdue unpaid occurrences from prior cycles; deduplicate by stable occurrence identity such as `(planId, dueOn)` under the repository's actual contract.
2. Include repeating plans **only for occurrences in this window**, not infinite future commitments or recurring transactions inferred from past patterns.
3. Loan installments are represented by `LOAN_INSTALLMENT` Planned Payments; count each occurrence **once**. Do not also subtract a loan's stored installment value, a Debt Goal target, or a historical repayment.
4. Deduct **outstanding** amounts net of valid settlements. A reversal restores any unpaid portion in line with the existing Planned Payments implementation. For partial settlements, reserve only the unpaid remainder.
5. Exclude skipped/cancelled occurrences according to recorded rules. Paused plans should follow the actual pause schedule.
6. Flag overdue amounts as a separate line in the UI while including them in `P_c`; avoid adding them again to the cycle's ordinary due amount.
7. If plan history is incomplete because of archived plans or rewritten schedules, state the limit rather than fabricating a past obligation. MVP primarily calculates today's remaining obligations.
8. Do not treat lent-loan repayments or any expected inflow as eligible positive cash.
9. If a loan installment exists but has no corresponding active Planned Payment, do not infer it from the loan details silently. Surface a setup/data-completeness prompt as appropriate.

**Cycle-based aggregation is necessary:** the existing `stillDue()` calculation is described as calendar-month-based. Reuse its settlement engine, but do not pass a calendar-month window to To spend when the selected cycle runs 25th→24th.

## 7. Essential budgets and verified Planned Payment overlap

Budgets are already implemented with **one or many categories per budget**. One grouped Essential budget has **one shared limit**; never subtract one remaining reserve per member category.

For each effective **Essential** budget `b` in the active cycle, denominated in currency `c`:

- `L_b`: its one cycle budget limit.
- `A_b`: net *eligible posted* spending in all of its effective member categories during the current cycle, using the shared ledger classifier and historical FX conventions.
- `R_b = max(0, L_b − A_b)`: the remaining essential budget limit.
- `Q_b`: outstanding portions of Planned Payment occurrences that are **explicitly associated** with this budget (as a whole), due through cycle end or overdue, with verified attribution and compatible currency. Each occurrence may contribute to `Q_b` for **at most one budget**.
- `Extra_b = max(0, R_b − Q_b)`.

Then:

`B_c = Σ Extra_b`, summed **once per Essential budget**.

The global `P_c` already includes **all** eligible unpaid plans, including those used in `Q_b`. Therefore the combined protection is `P_c + B_c`, *not* `P_c + Σ R_b` when verified overlaps exist.

### Critical linkage safeguards

- A budget-plan link is a verified *inclusion relationship*, not proof derived from a category match, same amount, same date or same payee.
- An association alone is insufficient if the occurrence/settlement's currency or categorization cannot actually be reconciled to the budget's covered categories. In that case set that occurrence's eligible `Q_b` offset to zero, flag **possible overlap**, and retain conservative full protection.
- Do not offset an unpaid plan through two grouped budgets, or through multiple categories within a grouped budget.
- Do **not** offset against Discretionary budgets: their remaining limits are *not protected as additional funds*, even if they link to a plan. Such plans are still protected in `P_c`.
- Budget changes during a cycle and one-cycle membership overrides must use that cycle's actual effective budget definition. Do not silently rewrite historical budget data.
- Partial settlement, refund/reversal, fee components and multi-currency cases need exact attribution and test coverage.
- Over-budget Essential budgets contribute `Extra_b = 0`; do not present that as a safe or healthy result, since required future obligations still remain in `P_c`.
- **Do not introduce a separate Essential Spending Allowance** in To spend. Existing Essential budgets replace that concept.
- Unbudgeted necessities and missing Essential budgets create an **incomplete protection** warning; do not invent an estimate or pretend all necessities are covered.

### Open Goal↔Planned Payment overlap

A plan may be intended to be paid using money already allocated to a Savings Goal. **Budget↔plan linkage does not prove Goal↔plan linkage.** For MVP, if there is no explicit reliable Goal↔occurrence funding relationship, keep both `G_c` and `P_c` protected. Explain that the result may be conservative. Do not guess an offset using transaction similarity. Record a future design item for verified, amount-bounded Goal↔occurrence funding (including partial use and multi-currency), without implementing it automatically now.

## 8. Example: an internally consistent calculation

Assume all figures are RWF and the cycle has **10 calendar days including today** remaining:

| Component | Amount (RWF) | Explanation |
|---|---:|---|
| Eligible recorded balances (`E`) | 600,000 | Current eligible accounts only |
| Backed Savings Goal reservations (`G`) | 80,000 | From these eligible accounts only |
| Unpaid plans (`P`) | 200,000 | Rent 150,000 + loan installment 50,000 |
| Essential Housing budget remaining (`R_H`) | 180,000 | Rent plan 150,000 explicitly included |
| Housing linked outstanding (`Q_H`) | 150,000 | Verified plan overlap |
| Housing additional reserve (`Extra_H`) | 30,000 | 180,000 − 150,000 |
| Essential Groceries budget remaining (`Extra_G`) | 100,000 | No linked plan |
| Safety cushion (`C`) | 50,000 | User-configured |
| **Safe to Spend** | **140,000** | `600,000 − 80,000 − 200,000 − (30,000 + 100,000) − 50,000` |
| **Daily guide** | **14,000** | `140,000 / 10` |

**Settlement consistency test:** The user pays RWF 50,000 toward rent, and the payment is eligible Housing spending. Their recorded eligible balances become **550,000**; unpaid plans fall to **150,000** (rent 100,000 + loan 50,000); the Housing remaining budget falls to **130,000**, and its linked outstanding falls to **100,000**, leaving `Extra_H = 30,000`. With the other amounts unchanged, Safe to Spend remains **140,000**, as intended. The RWF 50,000 payment is not subtracted twice.

This invariance applies only when the settlement and budget attribution are consistent. An unlinked plan may intentionally result in a conservative estimate.

## 9. Safety cushion and configuration

Use a **user-specified fixed cushion per currency**, persistent across cycles until changed:

- Non-negative integer minor units; one effective value for each currency.
- Default **not configured** rather than silently inventing RWF 50,000 or a percentage. When not configured, calculate an explicitly labelled *provisional* figure using zero cushion **only if all other inputs are complete**, and explain “No safety cushion set.” Never imply the user chose a zero cushion.
- A user can explicitly choose a cushion of zero; that is different from “not configured.”
- Changing the cushion affects To spend only, not Goals allocations, budgets, account balances, or the ledger.
- Reuse the existing on-device settings/preferences persistence if appropriate. If schema changes are needed, verify version, migration, backup and full-release requirements.
- Do not silently auto-adjust the cushion from history or expected income.

**Data-completeness statuses:** distinguish `configuredComplete`, `missingCushion`, `missingEssentialBudgets`, `possibleOverlap`, `missingFx`, `staleRecordedBalances`, `unreconciledObligations` and `underfundedGoals` as independently visible issues. Not all are equal: missing FX for a required conversion is *unavailable*; absent cushion or incomplete essentials yields a *provisional* result, not a guaranteed safe figure. Use exact project names in implementation if the repository has an established status model.

## 10. Multi-currency and incomplete-data policy

1. Compute `E`, `G`, `P`, Essential extras and cushion **by currency first**.
2. Do not treat a USD balance as automatically available for an RWF obligation; currency exchange and transferability are not assumed.
3. Budgets use their own configured currency; posted member-category transactions convert according to existing rules. Verify whether an obligation in a different currency can be **reliably** reconciled with the budget's linked-plan inclusion. If not, **do not claim an offset** and mark the relationship incomplete.
4. If the user's eligible funds and protected commitments span currencies, show **separate per-currency results**. An optional RWF consolidated reference figure may be displayed only if conversion inputs are complete, with an explicit valuation label and warning that currencies are not interchangeable on demand. It is not the primary Safe to Spend amount.
5. Stored transaction conversion takes precedence for historical actual spending; use the appropriate historical RateBook entry only when valid. Expected obligation valuation uses the current/planning-date reliable rate where cross-currency aggregation is explicitly supported, and is not disguised as a historical transaction rate.
6. Missing required FX, unmapped currencies or ambiguous fee attribution must not silently lower deductions or create falsely high Safe to Spend. Show affected currency/section and block misleading totals.
7. Preserve negative eligible balances in the calculation with visible context; do not hide the negative side by summing only positive accounts.

## 11. Screen structure and UX flows

**Navigation:** add **To spend** as an Insights tab after verifying the current `Month`, `Trends`, `Progress` tab implementation. Do not add a sixth bottom-navigation destination.

### Main screen (one scroll)

1. **Safe to Spend** — largest monetary figure, currency-labelled; if `F < 0`, show **Shortfall** with magnitude rather than a reassuring green zero. If provisional, say so at the point of display.
2. **Daily Spending Guide** — amount `Daily`, number of remaining days, exact cycle end date; label “Suggested average per day,” not “guaranteed safe today.”
3. **Planning coverage** — short status such as “Based on recorded balances; check missing essential budgets and your cushion.”
4. **Protected funds breakdown** — eligible recorded balances, backed Goal reservations, overdue commitments, remaining-cycle commitments, Essential budget extras (one per grouped budget), safety cushion, raw result.
5. **Your commitments** — amount/count and earliest due date; drill into Planned Payments.
6. **Essential budgets** — grouped and individual budget names, remaining values and any verified plan-covered amount; drill into More → Budgets.
7. **Goals** — compact total backed from eligible accounts only; drill into Goals.
8. **Settings** — safety cushion and link to the existing spending-cycle preference. Avoid duplicating a second cycle setting.
9. **How calculated** — expandable concise formula and source dates; surface unresolved overlaps, missing data and unsupported currencies.

**Data states:** no eligible accounts, no plans, no goals, no essential budgets, zero genuine obligations, actual shortfall, rates unavailable, stale balances, zero cushion configured, cushion not configured and a change of cycle. Distinguish genuine zeros from “not configured.” On a new user with no data, show actions to add an account, Planned Payment, Budget and Goal rather than placeholder numeric claims.

**Privacy/accessibility:** Reuse existing eye state and mask every amount (headline, breakdown, labels, charts, semantics, shared screen snapshots where feasible). Percentages and non-monetary day counts may remain. Dark mode, local currency formatting, dynamic text, small phones, screen-reader descriptions and non-color-only warning cues are mandatory.

### Daily guide behavior (MVP boundary)

- **Guide is recomputed from current Safe to Spend and remaining days**; it automatically adjusts as posted activity, goals, plans, budgets or the calendar date changes.
- Do **not** subtract “spent today” from the Guide a second time. Today's posted spending already changes recorded balances (and applicable budget/plan remainders). A separate **“Remaining today”** meter would require a stable day-opening baseline, treatment of early/late transactions and midnight rollover; defer unless independently designed and tested.
- Rounding should never overstate a spendable amount; keep exact integer units internally and round down for displayed guidance.
- A day with positive `S` but an overdue/near-term large obligation should still show the full protected-obligation deduction and a relevant due-date warning; daily averaging is not a payment schedule.

## 12. Data model, services and performance

Prefer **read-only composition** of existing repositories. Proposed service boundaries (adapt names to current code rather than forcing a new architecture):

- `CycleResolver`: reuse Budgeting's validated active-cycle boundaries and remaining-day calculation.
- `EligibleBalanceReader`: eligible recorded account balances per currency, with timestamp/completeness.
- `GoalsFundingReader`: backed reservations per eligible account; underfunding indicators.
- `CycleCommitmentsReader`: outstanding due-through-cycle and overdue occurrences with identities and valid settlements.
- `BudgetProtectionReader`: effective Essential budget remainders, grouping, verified plan links and per-budget offsets; no duplicate category/plan membership.
- `SafetyCushionPreferences`: currency-specific fixed amount plus configured/unconfigured flag.
- `ToSpendCalculator`: pure deterministic composition, returns components, raw flexible amount, non-negative display, shortfall, daily guide, flags, as-of date and link targets.

**Suggested read DTO:** `ToSpendSnapshot { cycle, currency, asOf, recordedEligible, backedGoals, dueThisCycle, overdue, extraEssentialByBudget, cushion, rawFlexible, spendable, shortfall, remainingDays, dailyGuide, completenessFlags, componentRefs }`. Keep evidence references for drill-down and test reconciliation. Do not persist the computed balance as a new money source.

- No database reads or aggregation loops in Flutter `build()`; derive and cache a snapshot asynchronously / using established repository pattern.
- Invalidate on posted/backdated/reversed transactions; account inclusion/archive; Goal allocate/release/use/move; plan create/edit/pause/settlement/reversal; budget type, limit, membership, category edits or plan association; FX updates; cycle preference; safety cushion; and local day/cycle rollover.
- Use indexed date/plan/cycle queries and aggregate grouped budgets in batches rather than N+1 queries. Preserve the existing financial classifier to avoid regressions in Activity/Insights.
- All data remains on device. Do not upload statements, plans, income, balances or Goals data to external services.

### Migration and release gate

If safety-cushion preferences fit the existing settings store, a new database migration may be unnecessary. Verify before deciding. If any migration is required, add a new versioned migration and test the real previous-version DB and backup restores. Older app builds may refuse upgraded databases; **do not ship a schema upgrade as a Shorebird-only patch**. No automatic deployment or publishing.

## 13. Milestones and implementation gates

### Milestone 0 — Codebase confirmation and finalized contract

- Validate every source in section 2; compare shipped Budgeting/Goals contracts with assumptions in this document.
- Verify the 24th/month-end cycle mapping and the actual budget→plan overlap API.
- Decide whether the existing preferences store can persist per-currency cushions without migration.
- Record any impossible cases with an explicit blocking/incomplete UI rule.

**Gate:** An engineer can trace each subtraction to one authoritative repository; no double-owned financial rule.

### Milestone 1 — Pure calculation engine and tests

- Implement cycle balance, Goal backing, occurrence-level commitments, and grouped Essential budget extras using verified plan links.
- Implement pure formula, shortfall, per-currency completeness and days remaining; reconcile against hand-calculated fixtures before UI.
- Prove the rent partial-settlement invariant from section 8; prove spending is never subtracted twice.

**Gate:** Numeric tests pass for every component and no duplicates across plans, budgets or Goal reservations.

### Milestone 2 — Settings and readiness states

- Implement persistent per-currency fixed cushion; explicit unconfigured versus zero.
- Implement missing Essential budget and conservative possible-overlap warnings; handle stale/incomplete recorded balances and missing FX.
- Implement event-based invalidation, daily/cycle rollover, and performant snapshot reads.

**Gate:** Every missing-input state has defined user-facing behavior; no falsely confident number is displayed.

### Milestone 3 — To spend screen and navigation

- Implement To spend tab; main figures, cycle label, breakdown, source drill-throughs, cushion configuration and privacy.
- Test small-screen/dark mode/large font, zero/negative states, and accessibility.

**Gate:** Real on-device data produces explainable numbers and visible warnings without blocking existing payment flows.

### Milestone 4 — Regression, performance and release readiness

- Run existing Activity, Insights, Goals, Loans, Planned Payments and Budgets regression suites.
- Validate app startup with existing DB and backed-up user data; assess schema/full-release constraints.
- Benchmark ordinary and large local ledgers; review app frame-time impact, cache invalidation and cycle rollover.
- Document gaps, test evidence and release notes; do not publish automatically.

**Gate:** Acceptance criteria all pass or are explicitly reported as unmet.

## 14. Essential acceptance tests

### Cash-flow and no-double-counting

- No commitments: eligible balance less backed Goals and cushion, with clear Essential-budget completeness state.
- A payment already posted: eligible balance reduces; no separate “spent” subtraction.
- Salary actually received increases eligible balance; expected salary does not.
- Loan payout recorded increases balance if posted to an eligible account; expected payout does not.
- Transfer between two eligible accounts of same currency has no net impact (except fees); transfer out to savings decreases eligible balances.
- Negative eligible account balance lowers total rather than being dropped.
- An actual debt repayment with matching Planned Payment settlement reduces both recorded funds and remaining obligation; its net Safe to Spend effect follows the correct protected-obligation logic.

### Goals

- Savings Goal reserve backed from bank account reduces flexible funds once; same nominal allocation from Savings account does not.
- Two Goals sharing an underfunded eligible account use the capped account-backed total once; warning visible.
- Goal allocation released without cash movement increases flexible funds if still backed, not net worth.
- Goal use with a real expense decreases eligible balance and releases backed reservation without duplicate subtraction.
- Allocation moved between eligible accounts keeps backing consistent without creating cash; moving to excluded account changes eligible-reservation deduction correctly.
- A Goal intended to fund an unpaid plan without a verified Goal↔plan link remains conservatively double protected and receives a transparency warning.

### Planned Payments / Loans

- Recurring plan has only occurrences due by cycle end; next-cycle occurrences excluded.
- Overdue plan from previous cycle included once, separately from due-this-cycle.
- Partial settlement, two payments for one occurrence, refund or reversal restore correct outstanding.
- Same-amount plans remain two real obligations; cancelled/skipped and paused occurrences follow existing rules.
- Loan installment plan included once; neither loan detail installment nor Debt Goal balance added again.
- Lent-loan expected income excluded.

### Single-category and grouped Essential budgets

- One-category Essential budget and grouped Essential budget each contribute exactly **one** remaining limit.
- Multiple member categories sum to one budget actual; category membership conflict never creates two reserves.
- Essential Housing 150k with linked rent 150k: protects 150k, not 300k.
- Essential Housing 180k with linked rent 150k: protects 180k, not 330k.
- Grouped Household 200k, eligible actual 20k, linked outstanding 110k: protects 180k for that budget and those linked obligations, not 290k.
- Partial rent settlement 50k of 150k keeps effective protected amount consistent with recorded cash reduction.
- Discretionary remainder never deducted as an extra reserve; its planned obligations remain protected in `P`.
- Unlinked plan does not offset budget on category/name similarity. Flag conservative overlap.
- Explicit plan link with incompatible currency or category/settlement mismatch cannot silently offset.
- Over-budget Essential budget does not create negative reserve; an overdraft still affects eligible account balances.

### Currencies, dates, lifecycle, privacy

- Each native currency gets its own accurate result; missing FX does not fabricate a consolidated total or offset.
- Posted FX conversions use correct stored/historical rates; obligation exchange-date convention explicitly tested.
- 24th-ending and month-end cycles, Feb 28/29, 30/31 days, year boundary, timezone/travel and near-midnight transactions.
- Current cycle rollover and local-day change invalidate the guide.
- Change of budget membership/limit, Goals funding, Plan settlement and account balance refresh invalidate computed snapshots.
- Safety cushion not set vs explicitly zero, currency-specific values, persisted settings and backup/restore.
- No eligible account, genuine zero commitments, missing Essential budgets, uncategorized spend, stale/uncertain balances and shortfall.
- Privacy eye hides **every** monetary text and accessibility description; remaining-day count may show.
- Small screens, dynamic fonts and dark mode; query/performance benchmarks.
- Existing financial flows produce unchanged ledger/net-worth totals after To spend is enabled.

## 15. Outstanding decisions and verification checklist

The following are **code-audit questions**, not invitations to redesign the feature:

1. Does the shipped Budgeting module expose **per-budget verified-linked outstanding** amounts, or must To spend add a small read-only query for it?
2. What exact cycle does `MonthStartSetting` produce today? Can it directly express an end on the 24th, and does Budgeting use the approved cycle boundaries?
3. Does `goals.funding()` expose the per-account backed aggregate required without adding uncertainty ranges from each Goal?
4. Do actual plan settlements, fees and expense categorization provide enough detail to authorize each budget-plan offset?
5. How are incomplete essential budgets, recorded-balance staleness and FX gaps represented in existing UI/state models?
6. Can a fixed per-currency cushion be persisted through the existing preference store without a migration?
7. Which navigation pattern best accommodates a fourth Insights tab on small screens (scrollable tabs or another established native pattern), without changing bottom navigation?
8. What stable links do Goals and Planned Payments currently have? Until verified, retain the conservative Goal↔plan overlap rule and document it as a limitation.

**Product defaults established by this plan:** No expected income in Safe to Spend; Essentials are protected through Budgets instead of a separate allowance; a missing cushion is not the same as zero; the result is provisional when essential coverage is missing; no automatic Goal↔plan offset; no independent daily-spending ledger; no automatic app deployment.

## 16. Definition of Done

To spend is ready for release only when:

- A user can open Insights → To spend and see accurate, explainable per-currency Safe to Spend, shortfall if applicable, days remaining and suggested Daily Spending Guide using the chosen cycle.
- All required components come from authoritative Accounts, Goals, Planned Payments and Budgets repositories, without a new ledger or a second classifier.
- Grouped Essential budgets and linked Planned Payments never create duplicate protection; unverified overlaps are conservative **and clearly disclosed**.
- Actual completed spending is accounted for through recorded balances, never deducted again. Unreceived income is excluded.
- Unconfigured cushion/essential budgets, missing FX and other incomplete states are clearly distinguished from genuine zeros, and no unsupported “safe” guarantee is given.
- Existing app privacy, accessibility, responsiveness, data integrity and performance requirements pass.
- All relevant automated suites and migration/restore tests (if needed) have been executed, with results reported truthfully; no automatic publication occurs.

**Implementation order:** Confirm shipped contracts → calculate and test → configure cushion/data states → implement To spend UI → regression and release review → later Advisory. This plan authorizes planning; coding begins only after the codebase validation step confirms the assumptions.
