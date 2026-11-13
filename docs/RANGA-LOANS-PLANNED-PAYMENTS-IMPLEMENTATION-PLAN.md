# Ranga — Loans & Planned Payments Implementation Plan

**Version:** 1.0  
**Status:** Proposed post-MVP plan  
**Platform:** Flutter (Android-first), local-first SQLite  
**Dependencies:** Existing accounts, full ledger, beneficiaries, multi-currency, and USSD payment initiation  
**Sequence:** Planned Payments → Loans → Integration/QA → Insights (separate work)

---

## 1. Objective and scope

Build two connected features without disrupting Ranga's payments-first design or ledger integrity:

1. **Planned Payments:** one-time and recurring commitments, due dates, optional reminders, and links to actual payments.
2. **Loans:** liabilities, outstanding principal, loan installments, and repayment history; installments reuse Planned Payments.

**Fundamental rule:** A planned payment is an *obligation*, not a completed transaction. Creating, editing, or rescheduling one **must never change an account balance**. Only properly posted ledger entries change balances.

### First-release capabilities

| Area | Required (P0) | Later (P1+) |
|---|---|---|
| Planned Payments | Create/edit/pause/archive, one-time and recurring dates, due/overdue/paid/partial states, notifications, transaction linking | Advanced recurrence patterns, attachments |
| Payment action | Prefill Pay from a commitment and use existing eligible USSD sources; record payment manually | Provider-triggered recurring execution |
| Loans | Add existing/new loan, track principal, manual repayment schedule, installments, repayments split into principal/interest/fees | Standard amortization calculators, variable-rate schedules |
| Shared | Currency-aware amounts, offline persistence, ledger reconciliation, accessible light/dark UI | Cloud sync, predictive analytics |

**Out of scope:** Insights, automated silent payments, lending/underwriting, new PSP/bank rails, guaranteed payment settlement, live bank loan synchronization, tax/investments, complex accrual accounting, and mandatory cloud services.

### Definition of success

A user can schedule monthly rent, be reminded, initiate or manually record its payment, and connect the real ledger transaction to the due occurrence without duplicate spending. They can also add an existing loan, see its outstanding liability, schedule installments, record a partial repayment, and observe correct principal and expense postings.

---

## 2. Audit and architectural foundation

Inspect existing Flutter models, SQLite tables, migrations, accounts (including liability types), ledger postings, recurring-item logic, payment attempts, beneficiaries, categories, notification utilities, and currency support. Reuse working abstractions; do not introduce a parallel financial ledger or duplicate recurrence engine.

### Shared domain model

| Entity | Main fields and purpose |
|---|---|
| `Obligation` | ID, type (`one_time`, `recurring`, `loan_installment`), name, expected Money amount/currency, start date, recurrence rule/end date, optional beneficiary/category/source account, reminder settings, active/paused/archived status |
| `ObligationOccurrence` | ID, obligation ID, stable unique occurrence key, due *calendar date*, expected amount/currency, overrides, explicit skipped/cancelled state; due/overdue derived from date and unsettled amount |
| `ObligationSettlement` | Occurrence ID, **existing posted ledger transaction ID**, allocated amount and currency, timestamps; guards against duplicate allocation |
| `Loan` | ID, lender, title, currency, original principal, origination date, linked liability ledger account, loan terms (optional), status |
| `LoanInstallment` | Loan ID, associated obligation occurrence, scheduled principal/interest/fee amounts and due date |
| `LoanRepaymentAllocation` | Repayment ledger transaction ID, loan/installment ID, applied principal, interest and fees |

Use project naming conventions and existing `Money` representations. Store monetary amounts in exact minor units, foreign keys and unique constraints in SQLite, plus indexes on due date, obligation, and linked transaction. For cross-currency settlements, preserve original/settled amounts, FX rate, date, and rounding.

### Key invariants

- A schedule or pending USSD attempt **never posts ledger entries**.
- One real payment exists **once** in the ledger, even if referenced from a loan installment and Planned Payments.
- Preserve historical recipient snapshots, occurrences, corrections, and reversal entries.
- A loan disbursement increases an asset and a liability; it is **not income**.
- Loan principal repayment reduces a liability; it is **not an expense**. Interest and fees are generally expenses.
- Do not mark a payment provider-confirmed merely because the user reports it succeeded.
- Calculate due/overdue from local dates; store due dates separately from notification timestamps and timezone.

---

## 3. Phase 0 — Technical preparation

| ID | Task | Priority |
|---|---|---|
| PREP-01 | Audit current domain, schema, and UI patterns | P0 |
| PREP-02 | Define obligation/occurrence/settlement and loan-to-ledger contracts | P0 |
| PREP-03 | Design versioned SQLite migration with backup/restore strategy | P0 |
| PREP-04 | Add domain tests for recurrence, money precision, and ledger invariants | P0 |

**Exit:** Reviewed schema and migration plan, clearly defined posting rules, no disruption to existing account balances.

---

## 4. Phase 1 — Planned Payments

### 4.1 Create and manage commitments

Offer a concise form with title, amount, currency, due date, recurrence (`once`, `weekly`, `monthly`, `yearly`), optional end date, beneficiary, category, preferred source account, and reminder. Allow edit, pause/resume, archive, and cancel/skip specific occurrences. Recipients and accounts are optional when creating the commitment.

Examples: rent, school fees, mobile-data subscription, family support, insurance, one-off purchases.

### 4.2 Generate occurrences

- Generate occurrences idempotently over a limited future horizon (e.g., 90 days), extending on demand.
- Unique occurrence keys prevent duplicates after restarts or edits.
- Handle dates 29/30/31, February, leap years, and recurrence end dates. Recommended monthly rule: **last valid calendar day** if a configured day does not exist.
- Do not rewrite historical completed installments when a recurring series changes. Permit editing one occurrence separately from future ones as an enhancement.
- Treat `upcoming`, `due`, `overdue`, `partially_paid`, `paid`, `skipped`, and `cancelled` distinctly. Compute due/overdue from today and remaining balance; store explicit user choices and settlement links.

### 4.3 Reminders

Support opt-in local notifications (such as 3 days before, 1 day before, or due day), with duplicate guards. Respect Android notification permissions, OS battery restrictions, and sensitive lock-screen settings. Reschedule or cancel on edits and settlement. Do not assume exact delivery times or request exact-alarm permissions without a justified need.

### 4.4 Pay and reconcile

Two entry paths must share settlement logic:

1. **Record manually:** Open existing transaction flow, create the actual ledger entry and link it to the occurrence.
2. **Pay now:** Open existing Pay composer with compatible recipient, amount and eligible funding account prefilled; trigger supported user-authorized USSD. Keep occurrence pending until a real posted transaction is linked.

Also allow **link existing transaction** for imported SMS or manually recorded activity. Use amount, date, currency, account, and beneficiary as candidate-match signals, but require user confirmation for ambiguous matches. Never create a second expense merely because the user links a transaction. Support multiple partial settlements and calculate `remaining = expected − allocated`; prohibit unintended over-allocation.

### 4.5 UI placement

- **More → Planned Payments:** list Upcoming / Overdue / Completed / Archived, create/edit, details, upcoming calendar.
- **Home → Coming up:** next important planned occurrence, without reordering the existing Net Worth → Accounts → Quick Send → Quick Actions hierarchy.
- **Pay:** prefilled details from a commitment, restricted to supported payment rails/currencies.
- **Activities/receipts:** actual transaction has a link to the obligation; no duplicate ledger feed item.

### Acceptance criteria

- [ ] All Planned Payment CRUD functions work offline and survive app restarts.
- [ ] Monthly recurrence is deterministic on the 31st and in leap years.
- [ ] Editing a recurring template does not duplicate or erase historic occurrences.
- [ ] Full and partial payments update the amount remaining accurately.
- [ ] Linking an existing transaction never posts another ledger entry.
- [ ] A pending, failed or cancelled USSD attempt cannot mark an occurrence paid.
- [ ] Reminders respect user permission, privacy settings, and cancellation.

---

## 5. Phase 2 — Loans

### 5.1 Loan setup

Support manually entered loans with lender, loan name, currency, original principal, origination date, **current outstanding principal**, optional rate, monthly installment, repayment frequency, next due date, term, fees, and notes. The loan must be backed by a linked **liability ledger account**. When adding an existing debt, record its opening liability through an appropriate balanced opening-entry mechanism; **do not invent income or a cash disbursement**.

For a new loan actually disbursed into a tracked account, post an atomic transaction that increases that asset account and the loan liability by the actual principal received. If fees are deducted from proceeds, record gross liability and net proceeds correctly; do not silently subtract fees from principal.

The outstanding principal is calculated from ledger liability postings, not from hypothetical future installments. Do not double-create a liability when existing loan account data is migrated. If a lender-reported balance includes accrued interest or fees, label or separately handle the difference rather than misclassifying it as principal.

### 5.2 Installment schedule

- Support manual installment creation (due date, principal component, interest component, fee component) and a simple repeated fixed-amount schedule where components are entered or known.
- Each installment creates one linked **Planned Payment occurrence**, not a new ledger transaction.
- Show next installment, total scheduled, and remaining; preserve edits to history.
- Defer complex amortization and variable-rate recalculation until calculation conventions, interest method, and rounding rules have been specified and tested.

### 5.3 Repayments and accounting

For a repayment, use **one atomic ledger transaction**, splitting actual funds as follows:

| Component | Effect |
|---|---|
| Principal repaid | Decreases the cash/bank asset **and** loan liability; not classified as spending |
| Interest paid | Decreases cash/bank and records interest expense, unless settling a previously accrued payable |
| Fees paid | Decreases cash/bank and records fee expense |

**Example:** RWF 185,000 repayment = RWF 150,000 principal + RWF 30,000 interest + RWF 5,000 fees. Cash decreases RWF 185,000; outstanding loan principal decreases RWF 150,000; expenses increase RWF 35,000. Every posting must balance.

- Allow partial repayment and split payments against one installment.
- Avoid allocating the same posted transaction twice; maintain stable repayment/allocation references.
- A user may link a manual repayment, an existing posted transaction, or a completed Ranga payment without duplicating cash movement.
- Require explicit treatment for extra/early repayments (reduce principal, settle a future installment, or leave unapplied) rather than auto-adjusting the schedule.
- Reversals must restore loan principal and unwind expenses through linked corrective postings while retaining the original history.
- If the funding account and loan currencies differ, use the established exact Money and FX-transfer rules; preserve the effective rate and both sides of the movement.

### 5.4 Loan UI

- **More → Loans:** Active / Closed list showing lender, outstanding principal, and next due installment.
- **Loan details:** Original principal, current outstanding, actual principal repaid, installment schedule, repayment history, and **Record repayment / Pay installment / Edit** actions.
- **Account details:** Loan liability accounts may link to the Loan screen.
- **Home:** A loan installment appears exactly once in Coming up through Planned Payments.

### Acceptance criteria

- [ ] Existing loans can be onboarded without fabricated income or a second opening balance.
- [ ] New loan disbursement updates both asset and liability, not income.
- [ ] Schedule creation changes no account balances.
- [ ] Principal, interest, and fees are posted to their correct ledger categories/accounts.
- [ ] Partial installments and overdues show correct remaining balances.
- [ ] Reversal restores expected account and loan figures.
- [ ] Loan installments are not duplicated on Home, Planned Payments, or Activities.
- [ ] Multi-currency loan repayments follow explicit FX and rounding rules.

---

## 6. Phase 3 — Integration and design

Preserve Ranga's existing **Home, Pay, Insights, Activities, More** navigation; **Insights remains out of scope**. Add Loans and Planned Payments to More, and surface the next due commitment on Home. Keep the flat Material light/dark design: cream, charcoal, deep evergreen and restrained mint, solid surfaces, accessible typography, and no gradients, glass effects, flowing decorations, or purple.

Use the project's responsive sizing tokens, logical layout constraints, proper system text scaling and minimum 48dp touch targets. Keep form fields concise and progressively reveal advanced options. Ensure archived funding accounts are not eligible for new Pay initiations, although historical records retain their references. Beneficiary edits must not rewrite historic payment destinations.

### Payment status integration

An obligation may be linked to a pending payment attempt for user convenience, but it is only settled by an actual posted transaction. Preserve confirmation provenance:

- **Provider/message-confirmed** according to a trustworthy integration or parser signal.
- **User-reported completed** when the user confirms the result but external verification is unavailable.
- **Pending/failed/cancelled** attempts cannot settle a due occurrence or update balances by themselves.

If a user marks an attempt as completed and Ranga posts a user-reported ledger transaction, the record must explicitly retain that provenance and must not be promoted to provider-confirmed without evidence.

---

## 7. Testing and edge cases

### Domain / unit tests

- One-off, weekly, monthly on 29–31, annual, leap year, end date and timezone changes.
- Duplicate occurrence generation after restart, migration, or schedule edit.
- Overdue, partial, cancelled, skipped, paused and archived states.
- Reminders that are denied, rescheduled, duplicated, or cancelled.
- Manual payment, SMS-imported payment, and USSD-created payment all linking to the same occurrence.
- Full, partial, multiple, early and overpayment allocations; reversals and refunds.
- Loan opening debt versus loan disbursement; principal/interest/fee ledger splits.
- Loan payoff, incomplete loan data, changed due dates and irregular installments.
- RWF/USD and differing currency precision, FX rate provenance and exact rounding.

### Integration / regression tests

- Forward SQLite migrations on a **copy of an existing user database**; validated backup/restore and pre-/post-migration balances.
- Atomic transactions: failed allocations or repayment writes leave neither half-posted ledger data nor half-settled obligations.
- App restarts, offline mode, changed system dates, notification permissions, and Android process termination during USSD handoff.
- Accessibility and responsive UI at 320, 360, 393, and 412dp widths; large system text; both themes.
- Query/performance tests on hundreds of occurrences; no synchronous SQLite queries in Flutter widget `build()` paths.

### Release-blocking invariants

1. Scheduled amounts cannot change cash balances until actual ledger posting.
2. Principal changes are liabilities/capital movements, not spending.
3. Loan disbursement is not earned income.
4. Interest and fees must be identifiable expenses or correctly settled accruals.
5. No settlement can count the same ledger movement twice.
6. A pending USSD attempt is not a completed payment.
7. Historic financial records, occurrence snapshots and reversal links remain auditable.

---

## 8. Prioritized backlog

| ID | Work item | Phase | Priority | Depends on |
|---|---|---|---|---|
| RPP-001 | Existing codebase/ledger audit | 0 | P0 | Existing app |
| RPP-002 | Obligation + occurrence schema/migration | 0–1 | P0 | RPP-001 |
| RPP-003 | Recurrence engine and idempotency tests | 1 | P0 | RPP-002 |
| RPP-004 | Planned Payment CRUD/list/detail screens | 1 | P0 | RPP-002 |
| RPP-005 | Reminder preferences and notifications | 1 | P0 | RPP-003 |
| RPP-006 | Settlement linking, partial payments, dedupe | 1 | P0 | RPP-002 |
| RPP-007 | Pay prefill and USSD-state integration | 1 | P0 | RPP-006 |
| RPP-008 | Home Coming up / More / Activities links | 1 | P0 | RPP-004 |
| RLN-001 | Loan model and liability-ledger integration | 2 | P0 | RPP-001 |
| RLN-002 | Existing debt and new disbursement posting | 2 | P0 | RLN-001 |
| RLN-003 | Installments linked to occurrences | 2 | P0 | RPP-003, RLN-001 |
| RLN-004 | Repayment posting/split/allocation/reversal | 2 | P0 | RLN-002, RPP-006 |
| RLN-005 | Loan list/details/schedule/repayment UI | 2 | P0 | RLN-003, RLN-004 |
| RLN-006 | Simple amortization generator | Later | P1 | RLN-003 |
| RQA-001 | Ledger, migration and regression test suite | 3 | P0 | Core tasks |
| RQA-002 | Device, accessibility, notification and offline QA | 3 | P0 | Core tasks |
| RQA-003 | Documentation, restore and release checklist | 3 | P0 | Core tasks |

**Delivery order:** Finish Planned Payments and validate settlement linking first. Loans then reuse the same occurrence, reminder and settlement mechanisms. Parallel UI development is fine once domain contracts are agreed.

---

## 9. Release gates

### Planned Payments

- [ ] Stable migration and no existing ledger regressions.
- [ ] Correct recurrence and status calculations across boundary dates.
- [ ] Reminders respect permission, cancellation and privacy.
- [ ] Existing transactions link without duplication.
- [ ] Partially paid and overdue occurrences reconcile.
- [ ] USSD handoff/pending remains separate from settlement.

### Loans

- [ ] Opening liability and disbursement accounting validated.
- [ ] Repayment splits exactly balance the ledger.
- [ ] Outstanding principal reconciles after partial repayments and reversals.
- [ ] Loan installments appear once across Home and Planned Payments.
- [ ] Multi-currency, offline and responsive UI tests pass.
- [ ] Upgrade, backup and restore tested on representative existing data.

A feature is done only when relevant tests pass, critical data-integrity issues are absent, existing documentation is updated, and rollback/restore procedures are documented.

---

## 10. Decisions to resolve during the initial audit

1. Does Ranga already represent loan liability accounts and balanced opening-equity postings? Avoid parallel models.
2. For monthly dates that do not exist, use the last day of the month (recommended) or skip?
3. Can variable-amount commitments be explicitly settled for less/more than their estimate?
4. How should extra repayments be applied to principal or future installments?
5. Which repayment allocation details are user-entered versus calculated from trustworthy lender terms?
6. Which existing SMS/provider signals can truly establish confirmation, and which remain user-reported?
7. If a source account is archived, should the obligation require selection of a new eligible account? **Recommended: yes.**

Record decisions in existing project documents before coding the affected functionality.

---

## 11. Handoff to Insights

After these releases, Insights can distinguish **historical spending and received money** (actual ledger entries) from **future cash requirements** (obligations). It can then show loan balances, principal repaid, interest expenses, missed installments, upcoming liabilities and cash-flow projections without treating planned amounts as settled transactions.

**Final scope boundary:** This plan delivers Loans and Planned Payments only; the Insights implementation is a subsequent project.
