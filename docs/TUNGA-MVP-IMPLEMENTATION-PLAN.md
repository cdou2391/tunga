# TUNGA — MVP IMPLEMENTATION PLAN

| Field | Value |
|---|---|
| Version | 1.0 |
| Date | 4 November 2026 |
| Status | Proposed for development |
| Platform | Flutter / Android-first |
| Implementation | New standalone codebase; Menya/Montra is a reference only |
| Architecture | Local-first; device SQLite; future optional synchronization |
| Product focus | Payment initiation and full financial ledger |

**Companion documents:** [TUNGA-PRD.md](./TUNGA-PRD.md), [TUNGA-DATA-MODEL.md](./TUNGA-DATA-MODEL.md)

> **MVP boundary:** Accounts, manual transactions/payments, a complete financial ledger, beneficiaries (including editing), and mobile money USSD payment initiation. **Insights are post-MVP.**

---

## 1. MVP Objective

The tunga MVP must enable users to:

1. Create and manage financial accounts.
2. Record income, expenses, payments, and transfers.
3. Maintain a complete, accurate financial ledger.
4. Create, edit, archive, search, and reuse payment beneficiaries.
5. Initiate supported mobile money payments through USSD.
6. View balances and complete financial transaction history.
7. Operate core financial tracking without internet connectivity.

The app should provide a complete and reliable accounting experience, with payment initiation integrated into (but not conflated with) the ledger.

**Payment initiation is not proof that money moved.**

### 1.1 Success Criteria

A user can:

- Create a mobile wallet or bank account, including its opening balance.
- Record income and expenses.
- Transfer money between owned tracked accounts.
- Save and update beneficiaries.
- Start a supported payment using a saved beneficiary.
- Select an eligible funding source and enter amount.
- Launch the authorized USSD flow.
- Record and understand the payment attempt's outcome.
- See financially posted movements reflected in balances.
- Search, filter, inspect, and export the ledger.
- Correct transactions without erasing audit history.

Cloud synchronization must not be required for these core features.

---

## 2. MVP Scope

### 2.1 Included

| Module | Functionality | Priority |
|---|---|---|
| Accounts | Create, view, edit, archive accounts | P0 |
| Accounts | Opening balances | P0 |
| Accounts | Accurate recorded balances | P0 |
| Transactions | Income and expenses | P0 |
| Transactions | Manual payments | P0 |
| Transactions | Transfers between owned accounts | P0 |
| Transactions | Edit descriptive transaction metadata | P0 |
| Transactions | Reverse/correct posted financial movements | P0 |
| Ledger | Full transaction history | P0 |
| Ledger | Search and filters | P0 |
| Ledger | Transaction details | P0 |
| Ledger | Atomic posting and consistent balances | P0 |
| Ledger | CSV export | P1 |
| Beneficiaries | Add, edit, archive/delete | P0 |
| Beneficiaries | Search and select for payments | P0 |
| Payments | Select recipient | P0 |
| Payments | Select eligible source account | P0 |
| Payments | Custom persistent numeric keypad | P0 |
| Payments | Suggested amounts | P0 |
| Payments | Payment review and confirmation | P0 |
| Payments | Supported USSD handoff | P0 |
| Payments | Attempt status, outcome and recovery | P0 |
| Home | Payments-first dashboard | P0 |
| Navigation | Home, Pay, Activities, More | P0 |
| Payments | Confirmation from matched provider messages | P1 |
| Home | Manual planned payments for "Coming up" | P1 |
| Engineering | Version control and release CI | P0 |
| Insights | Analytics module | **Post-MVP** |

### 2.2 Excluded

- Insights dashboard and trend analytics.
- Automated financial recommendations.
- Budget planning and savings goals.
- Family/shared finance.
- Direct bank API payment initiation.
- Settlement/custody inside tunga.
- eKash/other PSP integration beyond the supported USSD menus.
- Cloud account aggregation.
- QR payment execution.
- Bill-payment provider integration.
- Recurring payment automation.
- AI categorization.

Menya features outside this list do not carry over. Each one enters tunga only through a deliberate scope decision.

### 2.3 Payment Limitation

MVP initiation uses mobile money USSD, with each menu verified for tunga. tunga does not process settlement itself, and **USSD launch is not a confirmed payment**.

---

## 3. Implementation Architecture

### 3.1 Approach

Build tunga as a new Flutter application in its own repository. It shares no packages, dependencies, or copied source with Menya/Montra, and it has its own application ID, database, and signing key.

Use Menya as a working example: study its behavior, edge cases, and past mistakes, then design what suits tunga. Menya's architecture and schema are not constraints, and following one of its choices should be a deliberate decision.

### 3.2 Layers

- **Presentation:** Flutter screens, widgets, routing, state, design system, forms.
- **Domain:** Account rules, ledger posting, transfers, beneficiaries, payment intents and transitions.
- **Data:** SQLite, schema migrations, repositories, atomic persistence.
- **Integration:** Android USSD handoff, device services, future provider adapters.

### 3.3 Rules

- No direct database queries in widget `build()` methods.
- Financial postings are atomic, and each transaction's postings sum to zero per currency.
- UI updates are scoped to affected widgets.
- Posting operations must be idempotent where applicable.
- Monetary values use exact integer/decimal representations.
- Payment initiation alone never mutates a posted balance.
- Domain services own business rules; UI widgets do not reimplement them.

---

## 4. Phase 0 — Project Foundation

**Objective:** Stand up the separate tunga project and capture what is worth learning from Menya.

### Tasks

- [x] Create the tunga Flutter project and repository.
- [x] Add a CI workflow that tests every change and creates GitHub releases.
- [x] Create the tunga release signing key and add it to the repository's secrets.
- [x] ~~Study Menya's USSD, payment lifecycle, ledger, and beneficiary behavior as reference.~~ Dropped: not needed.
- [x] Verify each supported USSD menu on a physical device. Phone numbers and merchant codes both work.
- [x] Design the domain model and SQLite schema for tunga ([TUNGA-DATA-MODEL.md](./TUNGA-DATA-MODEL.md)).
- [x] Establish a database backup and migration strategy for tunga's own versions. Upgrades copy the data first, and More → Backup saves and restores an encrypted copy.
- [x] Introduce tunga theme tokens and brand assets.

### Deliverables

- Lessons-from-Menya notes.
- Domain model and schema design.
- Updated backlog.
- Migration and rollback plan.
- Shared design tokens.

### Exit Criteria

The project builds and releases through CI; the domain model is agreed; no Menya code or dependency is present.

---

## 5. Phase 1 — Accounts Management

**Objective:** Create and maintain the accounts used to track money and, where technically supported, initiate payments.

### 5.1 Account Types

Minimum:

- Current bank account.
- Savings bank account.
- Cash.
- Mobile money wallet.
- Credit card (a liability; shown as an amount owed).
- Prepaid card.
- Investment.
- Other.

Loan accounts are not committed for MVP, and the account model allows adding them later without a redesign.

### 5.2 Add Account

| Field | Requirement |
|---|---|
| Account name | Required |
| Account type | Required |
| Institution/provider | Required, except optional for investment and other, and not asked for cash |
| Currency | Required; default RWF |
| Opening balance | Required; enter 0 for an empty account. For a credit card, this is the amount owed. |
| Identifier | Optional unless required by payment integration |
| Color/icon | Optional |

### 5.3 Functional Tasks

- [x] Create account.
- [x] Validate required fields.
- [x] Post opening balance exactly once through the ledger.
- [x] Display account in Home and account directory.
- [x] Edit metadata.
- [x] Archive account without deleting history.
- [x] Exclude archived accounts from new transactions.
- [x] Distinguish **tracked** accounts from **payment-eligible** sources.
- [x] Support manual ledger-based balance adjustments.

### 5.4 Balance Policy

Balances derive from recorded opening positions and posted financial movements. An adjustment is a new auditable entry, not a silent overwrite. User-entered bank accounts are not automatically eligible for payments.

### Acceptance Criteria

- Creating an account makes it available for manual recording.
- Opening balance is posted exactly once.
- Income increases and expense decreases applicable asset accounts.
- Internal transfers adjust both accounts without changing net worth.
- Archiving never destroys history.
- Archiving removes the account from net worth, with a warning if it has a balance.

---

## 6. Phase 2 — Complete Financial Ledger

**Objective:** Make the ledger the authoritative accounting foundation for balances and history.

### 6.1 Transaction Types

1. Income.
2. Expense.
3. Manual payment.
4. Own-account transfer.
5. Opening balance.
6. Balance adjustment.
7. Refund.
8. Reversal/correction.
9. Associated provider fee when applicable.

A manual payment can be an expense linked to a beneficiary; it must not generate a duplicate expense entry.

### 6.2 Conceptual Model

**Transaction**

- Transaction ID.
- Type, date, creation time.
- Description, category.
- Beneficiary reference if applicable.
- Associated payment attempt reference.
- Origin (manual, imported, initiated) and evidence. A row exists only once posted; unresolved payments stay as payment intents and attempts.
- Audit timestamps.
- Correction/reversal relationship.

**Ledger Posting**

- Posting ID and transaction ID.
- Account/ledger-account ID.
- Signed amount, with all of a transaction's postings summing to zero per currency.
- Exact monetary amount and currency.

**Payment Attempt**

- Attempt ID.
- Recipient snapshot.
- Source account and intended amount.
- Provider/integration.
- Handoff timestamp and status.
- Evidence of outcome.
- Linked posted transaction if relevant.

The ledger is **double-entry**. Each category is backed by an internal income or expense account, and an uncategorized movement posts to an internal *Uncategorized* account. Users don't see these as accounts, and one transaction appears as one line in Activities. Beneficiaries, merchant codes, and other people's accounts are not ledger accounts; they stay as details on the transaction.

Changing a category moves the transaction's internal posting to another account without changing any tracked account's balance, and the change is recorded in audit history.

### 6.3 Posting Rules and Examples

**Income: RWF 100,000 into MoMo**
- Wallet increases by RWF 100,000.
- The internal income account records RWF 100,000, so income is recognized once.

**Expense: RWF 25,000 from bank**
- Bank decreases by RWF 25,000.
- The internal expense account records RWF 25,000, so the expense is recognized once.

**Own-account transfer: RWF 50,000 from bank to MoMo**
- Bank decreases RWF 50,000.
- MoMo increases RWF 50,000.
- Transfer principal creates neither income nor expense.

**Reversed expense**
- Original record remains.
- New linked reversing posting offsets it.
- Both remain visible.

### 6.4 Manual Transaction Form

Required controls:

- Type.
- Amount.
- Account.
- Category (where applicable).
- Date.
- Beneficiary (optional).
- Note/description (optional).

Own-account transfers choose source and destination rather than an expense category. Use progressive disclosure to minimize form length.

### 6.5 Ledger UI — Activities

- [x] Chronological transactions.
- [x] Income, expenses, transfers, refunds, reversals.
- [x] Payment attempts with accurate statuses: pending, failed and cancelled show in Activities.
- [x] Transaction detail view.
- [x] Filter by account, date, and type.
- [x] Filter by payment status.
- [x] Search.
- [x] Edit non-financial metadata.
- [x] Correct financial records through audit-preserving entries.
- [x] See reversals and linked records.
- [x] CSV export: account/date filters, optional opening balances, exact amounts,
  separate account/fee rows, saved references and audit links; Android save/share.

### Acceptance Criteria

- Every posted movement has a ledger representation.
- Every transaction's postings sum to zero per currency.
- Account balances reconcile with ledger.
- No unintended duplicate transactions.
- Failed/cancelled attempts do not reduce balances.
- Reversals remain traceable.
- App restart produces identical ledger totals.
- Archived account transactions remain accessible.

---

## 7. Phase 3 — Beneficiary Management

**Objective:** Enable reusable payment recipients that can be created and edited independently of historical transactions.

### 7.1 Beneficiary Model

- Display name.
- Person or business type.
- Payment provider/type.
- Phone number or supported destination identifier.
- Optional nickname and notes.
- Created/modified timestamps.
- Archived flag.

Separate beneficiary identity from destination details to allow multiple future payment routes per person.

### 7.2 Tasks

- [x] Add beneficiary.
- [x] Edit name, destination identifier, and eligible provider.
- [x] Archive from active lists.
- [x] Search and choose from Pay.
- [x] Show recent beneficiaries.
- [x] Detect likely duplicates.
- [x] Preserve historical associations and recipient snapshots.
- [x] Permit a payment to an unsaved recipient.

### 7.3 Integrity Rules

Changing a beneficiary today must not rewrite the destination details used for a past payment. Deleting/archiving a beneficiary never removes historical financial movements.

### Acceptance Criteria

- Existing beneficiary can be reused without typing details again.
- Edits affect future payment drafts, not past transactions.
- Archived beneficiary remains identifiable in history.
- Invalid destination identifiers are rejected or flagged per provider.

---

## 8. Phase 4 — Payment Initiation via USSD

**Objective:** Initiate supported mobile money payments from tunga's unified Pay flow.

### 8.1 Payment Composer

1. Recipient selector.
2. Large **centered** RWF amount.
3. Suggested amount chips.
4. Eligible funding-account selector.
5. **Persistent custom numeric keypad**.
6. Continue to payment review.

Apply the approved flat cream-and-green Material styling. No flowing shapes, gradients, glass, purple, or fluorescent orange.

### 8.2 User Journey

**Step 1 — Recipient**
- Select saved beneficiary or enter destination.
- Show name and destination.
- Validate according to supported provider rules.

**Step 2 — Amount**
- Enter via numeric keypad.
- Optional quick values such as 5,000 / 10,000 / 25,000 / 50,000 RWF.
- Validate positive amount and known limits.

**Step 3 — Funding Source**
- Select an eligible wallet.
- Show known/tracked balance with correct provenance.
- Reject unsupported tracked accounts as sources.

**Step 4 — Review**
- Show recipient, destination, provider, source, amount, and known fees.
- If fees cannot be verified, disclose uncertainty.
- Require explicit confirmation.

**Step 5 — USSD Handoff**
- Persist payment attempt.
- Invoke tunga's USSD handoff adapter.
- Launch external USSD application/session.
- Record handoff success/failure accurately.

**Step 6 — Return**
- Restore context even after app process interruption.
- Mark *awaiting confirmation* unless authoritative outcome exists.
- Let user report completion, failure, or cancellation.
- Accept a matching provider SMS or notification as evidence, labeled *Confirmed by message*.
- Distinguish user report, matched message, and independently verified completion.

**Step 7 — Ledger**
- When a provider message matches or the user reports completion, create a linked financial transaction with explicit provenance.
- Failed, cancelled, expired, and unresolved attempts never post.
- If both routes occur, the second adds evidence to the existing record and never posts again.
- Update tracked balances only through the ledger.

Unconfirmed initiation shall **never** automatically become a completed ledger movement.

### 8.3 Tasks

- [x] Build the payment orchestrator and rail contract, tested with a fake API-style rail. See section 5.4 of the data model.
- [x] Give every transaction and payment a short reference.
- [x] Build the USSD rail for MTN MoMo phone numbers and merchant codes. Tested with a real SIM.
- [ ] Support known eligible wallet providers. Airtel waits on a SIM for testing.
- [ ] Read provider texts from the SMS inbox, import past ones, and suggest accounts. See [TUNGA-SMS-PLAN.md](TUNGA-SMS-PLAN.md).
- [x] Funding source selection.
- [x] Saved/unsaved recipients.
- [x] Suggestions, centered amount, persistent keypad.
- [x] Payment review.
- [x] Persist attempts and status transitions.
- [x] Handoff errors, cancellation, failure, unknown result.
- [x] App restart/recovery.
- [x] Guard against duplicate attempts.
- [x] Link results to financial ledger exactly once.

### 8.4 Edge Cases

- Unsupported provider or account.
- Invalid destination.
- Zero/invalid/excessive amount.
- No eligible source.
- Missing USSD capability or permission.
- Launch/handoff failure.
- User exits external USSD.
- App killed mid-flow.
- User unsure whether payment succeeded.
- Rapid double-tap or repeated invocation.
- Tracked balance insufficient or out of date.

### Acceptance Criteria

- User can initiate supported payment through USSD.
- Ineligible accounts cannot be selected as funding sources.
- App never shows success merely because USSD opened.
- Attempts distinguish initiated, unknown, user-reported, confirmed-by-message, and provider-confirmed outcomes.
- Unresolved attempts do not debit ledger.
- One successful financial event cannot post twice.

---

## 9. Phase 5 — UI/UX Implementation

### 9.1 Design System

- One soft white for the canvas and surfaces, no shadows, generously rounded corners, and barely visible borders.
- Dark evergreen accents.
- A dark mode, switched in Settings: one neutral black with no tint, flat in the same way.
- Solid Material surfaces.
- Minimal decorative elements.
- No gradients/glass.
- Compact cards, consistent spacing and clear states.

### 9.2 Home

- tunga wordmark.
- Notifications (only if available) and profile.
- Primary Send Money.
- Supported quick actions, with unavailable actions appropriately gated.
- Stacked account overview.
- Compact ledger-derived balance/net-worth summary.
- Next planned payment when one exists (manual planned payments, P1; no automation).
- **No greeting or promotional tagline.**

### 9.3 Pay

- Recipient selector.
- Centered amount.
- Suggested values.
- Source account selector.
- Persistent numeric keypad.
- Continue, review, and outcome screens.

### 9.4 Activities

- Complete ledger and payment attempt history.
- Search and filters.
- Transaction details, addition and corrections.

### 9.5 More

- Accounts.
- Beneficiaries.
- Categories.
- Data export.
- Profile, with the settings.

### 9.6 Navigation

Long-term approved structure: **Home | Insights | Pay | Activities | More**, with an **upward arrow icon for More**.

**MVP recommendation:** Use four active destinations: **Home | Pay | Activities | More**. Introduce Insights as the fifth tab upon release of actual analytics; alternatively show an explicitly unavailable placeholder if five tabs must be retained from MVP. Never present empty/fictional analytics as functional. **Decided:** four tabs for MVP.

**Decided later:** the bar has five tabs, Home, Insights, Pay, Activities, and More, with Insights as an explicitly unavailable placeholder, and the app opens on Home. Accounts are on Home and in More.

### 9.7 Mockup

The [Home and Pay mockup](./tunga%20Fintech%20App%20UI%20Mockup.png) sets the visual direction for those screens, with the MVP adjustments listed in PRD section 13.8. The most important: Pay shows an eligible mobile money wallet as the source rather than a bank account, shows the recipient's destination, and labels balances by provenance. Unsupported quick actions look unavailable, and Home shows the net-worth figure without trends.

Pay follows its mockup, with tunga's own keypad, so the phone's keyboard never opens. The keypad types the destination number, then the amount. The source account comes just before the destination, and the category is chosen on the same screen, from pills in two rows with More for the rest. The review screen shows what will be dialled, and confirming dials straight to the PIN prompt.

---

## 10. Phase 6 — Quality Assurance and Release

### 10.1 Unit Tests

- Opening balance once only.
- Income/expense posting, with every transaction's postings summing to zero.
- Internal transfer.
- Adjustment and reversal.
- Payment lifecycle transitions.
- Duplicate prevention.
- Beneficiary validation.
- Keypad amount formatting.

### 10.2 Integration Tests

- Database migrations and atomicity.
- Repository persistence.
- Beneficiary edits.
- Payment attempt lifecycle.
- USSD handoff adapter.
- App restart and recovery.
- Ledger reconciliation.

### 10.3 UI Tests

- Add/edit/archive account.
- Record income, expense, transfer.
- Create/edit beneficiary.
- Initiate supported payment.
- Keypad and suggestions.
- Navigation and small screens.
- Font scaling/accessibility.

### 10.4 Regression & Migration

Preserve accounts, historical transactions, categories, recipients, balances, payment history, and preferences through forward migrations between tunga versions. **Never reset the user's database as a shortcut.** Importing data from Menya is not part of MVP.

### 10.5 Performance

Validate Home loading, account selection, large-ledger scrolling, keypad latency, screen transitions, and database operations on realistic data. Avoid synchronous/repeated SQLite queries caused by animated or rebuilding widgets.

### 10.6 Release Checklist

- [x] Account CRUD and opening balances pass.
- [x] Ledger posts correctly and reconciles.
- [x] Manual income, expenses, payments, transfers pass.
- [x] Corrections and reversals are traceable.
- [x] Beneficiary CRUD is functional.
- [x] Pay UI, keypad, suggested amounts and source selector pass.
- [x] USSD tested on physical Android devices, to a phone number and a merchant.
- [x] Attempt status/provenance accurately represented. A payment is marked completed when the provider's SMS arrives.
- [x] Duplicate posting prevented.
- [x] Core offline usage verified.
- [x] Upgrade migration between tunga versions tested.
- [x] Accessibility and security checks completed.
- [x] No blocking or critical defects. None observed.
- [ ] Brand/legal/distribution requirements reviewed.
- [x] Backup and rollback procedures documented. Covered by More → Backup (encrypted backup and restore) and the copy taken before each upgrade.

---

## 11. Sequence and Dependencies

| Stage | Deliverable | Depends on |
|---|---|---|
| 0 | Project foundation | None |
| 1 | Accounts | Stage 0 |
| 2 | Ledger and transactions | Stage 1 |
| 3 | Beneficiaries | Stage 0 |
| 4 | USSD and payment-to-ledger integration | Stages 2 and 3 |
| 5 | Home, Pay, Activities, More | Core domain services |
| 6 | Tests, hardening, release | All preceding stages |

UI and beneficiary work can proceed in parallel with ledger construction once contracts are agreed, but payment-to-ledger posting must rely on validated accounting rules.

---

## 12. Initial Development Backlog

| ID | Item | Priority | Stage |
|---|---|---|---|
| RAN-001 | Study Menya as a reference | P0 | 0 |
| RAN-002 | Define tunga design tokens | P0 | 0 |
| RAN-003 | Define navigation/feature gating | P0 | 0 |
| RAN-004 | Design schema and migration strategy | P0 | 0 |
| RAN-005 | Account CRUD | P0 | 1 |
| RAN-006 | Opening balance postings | P0 | 1 |
| RAN-007 | Ledger posting model | P0 | 2 |
| RAN-008 | Income/expenses | P0 | 2 |
| RAN-009 | Own-account transfers | P0 | 2 |
| RAN-010 | Corrections/reversals | P0 | 2 |
| RAN-011 | Ledger list, search, filters | P0 | 2 |
| RAN-012 | Transaction detail | P0 | 2 |
| RAN-013 | CSV export | P1 | 2 |
| RAN-014 | Beneficiary CRUD | P0 | 3 |
| RAN-015 | Beneficiary search/selection | P0 | 3 |
| RAN-016 | Payment composer | P0 | 4 |
| RAN-017 | Custom persistent keypad | P0 | 4 |
| RAN-018 | Funding-source selection | P0 | 4 |
| RAN-019 | Payment review | P0 | 4 |
| RAN-020 | USSD handoff adapter | P0 | 4 |
| RAN-021 | Payment status lifecycle | P0 | 4 |
| RAN-022 | Payment-ledger integration | P0 | 4 |
| RAN-023 | Home | P0 | 5 |
| RAN-024 | Activities UI | P0 | 5 |
| RAN-025 | More directory | P0 | 5 |
| RAN-026 | Unit/integration tests | P0 | 6 |
| RAN-027 | Physical Android device tests | P0 | 6 |
| RAN-028 | Migration/regression tests | P0 | 6 |
| RAN-029 | Release preparation | P0 | 6 |
| RAN-030 | Project setup and release CI | P0 | 0 |
| RAN-031 | Provider message matching | P1 | 4 |
| RAN-032 | Manual planned payments | P1 | 5 |
| RAN-033 | Design review, outcome, and Activities screens | P0 | 5 |

---

## 13. Post-MVP — Insights

**Do not include Insights in the MVP implementation.** Once the ledger is stable, build:

- Income/expense analysis.
- Spending by category.
- Cash-flow trend.
- Month-to-month comparisons.
- Savings analysis.
- Net-worth trends.
- Financial health indicators.
- Useful alerts/recommendations.

All calculations should derive from authoritative ledger data rather than parallel financial-calculation logic. Do not distract the critical MVP delivery with Insights development.

---

## 14. Definition of Done

The MVP is complete when users can:

- Create and manage accounts.
- Record income, expenses, manual payments and transfers.
- Inspect a complete and accurate ledger.
- Save, edit, and reuse beneficiaries.
- Initiate supported USSD payments safely.
- Understand the difference between payment attempted, self-reported, confirmed-by-message, and independently verified outcomes.

All balances reconcile; no duplicate postings; core features work offline; upgrades preserve data; and the UI conforms to approved flat Material styling.

**Financial Insights is explicitly out of MVP scope.**

---

**End — tunga MVP Implementation Plan v1.0**
