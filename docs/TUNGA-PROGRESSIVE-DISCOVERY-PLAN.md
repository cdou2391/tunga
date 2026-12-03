# Tunga — Progressive Discovery & Financial Enrichment

**Status:** Proposed implementation plan  
**Target:** Tunga Android application  
**Baseline:** `cdou2391/tunga`, `main` branch inspected December 2, 2026  
**Related modules:** Ledger, Payments, Accounts, Beneficiaries, Planned Payments, Budgets, Loans, Goals, Insights, To Spend, Onboarding

## 1. Objective

Make Tunga immediately useful as a payments-first application while enabling users to discover its broader financial management capabilities organically. Do not require users to configure a complete financial profile, understand financial terminology, or navigate the More screen to discover every capability.

Use the user's existing financial activity, including historical transactions imported on first installation, to identify relevant opportunities. Present contextual, actionable suggestions that progressively enrich the user's financial information through explicit confirmation.

The desired journey is:

1. Install Tunga, add or discover accounts, and begin making or tracking payments.
2. Discover relevant financial patterns, including patterns already present in imported history.
3. Gradually add recurring income, bills, budgets, loans, beneficiaries and goals when useful.
4. Improve the completeness and reliability of To Spend.
5. Enable increasingly precise financial advisory once the required information is available.

This is not a mandatory funnel. A user may remain a payments-only user indefinitely, skip suggestions, or access any advanced feature directly from the existing navigation.

### 1.1 Scope

- On-device contextual discovery and a persistent suggestion lifecycle.
- Initial analysis after historical transaction import and incremental analysis thereafter.
- A dedicated, reusable Home discovery banner slot.
- Contextual discovery within relevant existing screens and useful empty states.
- Prefilled creation and review flows using existing financial domain services.
- Financial readiness and missing-information guidance for To Spend.
- Privacy-preserving local diagnostics and regression tests.

### 1.2 Non-goals

- Redesigning the entire application or adding a main navigation tab.
- Introducing mandatory financial questionnaires, compulsory setup journeys or feature unlock gates.
- Automatically creating loans, budgets, goals, beneficiaries, planned payments or financial postings from inferred patterns.
- Replacing the ledger, payment state machine, categorization, recurring-payment detection or To Spend calculation.
- Implementing collaborative finance, cloud synchronization, or a remote AI service.
- Delivering a full financial advisory engine within the initial discovery milestones. The plan establishes its prerequisites; advisory is a separate subsequent delivery.

## 2. Existing implementation and reuse

The following paths were identified in the inspected repository. Confirm current APIs, schema version and behavior against the checkout before changing anything; names below are integration anchors, not a substitute for reading the implementation.

| Existing area | Integration anchor | Reuse |
|---|---|---|
| Onboarding | `lib/onboarding/onboarding_screen.dart` | Optional permissions, account discovery, restore and skip behavior |
| SMS import | `lib/payments/sms_history.dart` | Existing six-month history import; post-import completion signal |
| Account detection | `lib/payments/account_finder.dart` | Existing account discovery and review |
| Payment confirmation | `lib/payments/payment_orchestrator.dart`, `payment_status_screen.dart` | Successful payments and evidence-backed activity |
| Ledger | `lib/ledger/ledger.dart`, `ledger_types.dart` | Canonical posted activity, balances, currencies, reversal links |
| Recurring expense detection | `lib/insights/progress.dart`, `insights_tabs.dart` | Existing recurring costs and Plan it action |
| Category habits | `lib/categories/category_habits.dart` | Existing automatic categorization behavior |
| Beneficiaries | `lib/beneficiaries/beneficiary_book.dart`, `beneficiary_form_screen.dart` | Existing matching and save flows |
| Planned payments | `lib/planned/planned_book.dart`, `planned_types.dart`, `auto_link.dart`, `plan_form_screen.dart` | Existing occurrence, linking, income and payment logic |
| Budgets | `lib/budgets/budget_book.dart`, `budget_cycles.dart`, `budget_form_screen.dart` | Categories/groups, cycle history, essential/discretionary rules |
| Loans and goals | `lib/ledger/ledger_loans.dart`, `lib/loans/`, `lib/goals/` | Existing loan repayment, savings allocation and debt goal services |
| To Spend | `lib/insights/to_spend.dart`, `to_spend_view.dart`, `safety_cushions.dart` | Existing conservative financial calculation |
| Financial cycle | `lib/insights/month_start_setting.dart`, `month_bounds.dart` | Existing configurable month boundaries |
| Home | `lib/app/home_screen.dart` | Existing net worth, quick actions, accounts, Quick send, recent transactions and upcoming payments |
| More | `lib/app/more_screen.dart` | Keep direct access to all existing features |
| Notifications | `lib/notifications/service_notices_screen.dart` | Existing actionable financial confirmations; do not mix generic discovery with them |
| Transaction detail | `lib/transactions/transaction_detail_screen.dart` | Contextual actions attached to the transaction |
| Database and backup | `lib/data/database/`, `lib/backup/` | Encrypted storage, migration and restore conventions |

Do not duplicate features already implemented. In particular, reuse the existing recurring-cost detector and the existing loan and planned-payment confirmation flows. Where a detector currently produces display-oriented results, extract or extend a reusable read model without changing the existing financial behavior.

## 3. Core UX principles

1. Payments and automatic tracking remain the primary experience.
2. Discover features when relevant to the user, not when a feature happens to exist.
3. Lead with a concrete benefit, not a product feature name.
4. Ask for the minimum information necessary at each step.
5. Prefill information supported by observed evidence; distinguish estimates from facts.
6. Keep setup optional, easy to dismiss, and resumable where feasible.
7. Never infer that no loan, budget or commitment exists simply because no record has been created.
8. Keep Home uncluttered and the existing bottom navigation unchanged.
9. Use Tunga's existing flat Material design, theme tokens, spacing, amount formatting, currency handling, accessibility and light/dark mode.
10. No unrelated suggestion may interrupt an active payment, confirmation, import, authentication or financial correction flow.

## 4. First installation and historical import analysis

### 4.1 Onboarding remains lightweight

Keep the current onboarding benefits and optional message access, account discovery and biometric setup. Do not ask users for their income, household expenses, loans, budgets or goals during initial setup.

A user who declines SMS access must still be able to use Tunga. A notification-only user cannot import past SMS through that permission; use future recorded activity or manual entry instead. Users who restore a backup should not be treated as brand-new users or forced to repeat previously completed discovery steps.

### 4.2 Initial discovery pipeline

Historical SMS import already gives Tunga up to six months of supported transaction history. This is the first opportunity to perform financial pattern analysis. The discovery engine should run as a separate, non-blocking post-import stage, not while each imported message is being processed.

```mermaid
flowchart TD
    A[First installation or historical import] --> B[Existing account discovery and user selection]
    B --> C[Existing SMS import and ledger processing]
    C --> D[Existing balance reconciliation and category/linking rules]
    D --> E[Import batch finishes and committed ledger snapshot is available]
    E --> F[Run initial discovery analysis]
    F --> G[Generate and deduplicate eligible suggestions]
    G --> H[Persist suggestion queue in encrypted database]
    H --> I[Show one relevant Home banner]
    H --> J[Expose related suggestions in relevant screens]
    I --> K[User reviews, accepts, snoozes or dismisses]
    J --> K
    K --> L[Re-evaluate only affected candidates after changes]
```

The pipeline must respect existing import and evidence semantics. Do not reinterpret SMS independently, create additional transactions, or modify balances as part of discovery. Analyze canonical committed data, excluding or explicitly accounting for unresolved records according to the existing ledger rules.

**Timing and behavior:**

- Start analysis when account selection is resolved and the import batch has reached a consistent completion checkpoint, including existing reconciliation/linking/categorization steps applicable to that batch.
- Do not block Home, onboarding completion, first payment or access to the imported transactions while discovery is running.
- Use a bounded, coalesced evaluation over a detached read snapshot or equivalent safe approach consistent with the repository's SQLite access model. Never share a live SQLite connection across isolates unsafely.
- No full discovery scan for each individual SMS in a bulk import.
- If import is incomplete, interrupted, cancelled, fails or is resumed, analyze only a consistent committed snapshot and mark the evidence window incomplete; defer rules requiring complete history. Re-evaluate after completion.
- Persist enough metadata to make repeat imports, app restarts and resumed imports idempotent. Do not reset dismissed suggestions or count imported transactions as new spending merely because they are re-imported.
- If additional accounts are accepted later or transactions are corrected, invalidate affected candidates and re-evaluate them.
- The first banner is shown as soon as an eligible candidate is ready and the user is on an appropriate screen; there is no artificial waiting period of several days.

### 4.3 What can be discovered immediately?

| Discovery | Can be identified from initial import? | Limits |
|---|---|---|
| Frequently paid recipients | Yes | Require reliable recipient identifiers; exclude own-account transfers and ambiguous matches |
| Recurring bills or subscriptions | Yes | Require repeated, reasonably consistent payments; infer candidate, not confirmed obligation |
| Recurring income or salary | Yes, when supported by evidence | Do not classify every incoming transfer as salary; ask the user to confirm |
| Budget opportunities | Yes, if enough spending is categorized | Do not interpret missing history as zero spending; distinguish complete cycles from partial ones |
| Loan payouts and repayments | Yes, where provider evidence supports it | Never infer outstanding principal, interest or maturity from installments alone |
| Savings activity | Sometimes | Require reliable savings-account or transfer evidence; do not assume a goal or allocate funds |
| Frequently used merchants | Yes, if identifiable | Historic SMS cannot reconstruct a merchant's past physical location |
| Likely budgeting month start | Sometimes | Ask after confirming a regular income pattern; do not change the cycle automatically |
| Untracked accounts | Yes | Use the existing account-discovery flow, rather than a competing banner workflow |
| To Spend readiness gaps | Yes, from current state | Unknown obligations and incomplete coverage remain unknown |
| Precise extra loan repayment advice | Not reliably from history alone | Requires current, sufficiently complete commitments, loan terms and liquidity information |

### 4.4 Initial analysis example

Suppose the import identifies the following illustrative evidence:

- Three internet payments of about 35,000 RWF on similar monthly dates.
- Three salary-like deposits near the 25th of each month.
- Five payments to the same unsaved merchant.
- Three complete cycles of categorized grocery spending.
- A recognizable loan repayment message.

The engine may create five eligible candidates. It must **not** display five Home banners or automatically create five financial records. Rank the candidates, show one useful next step, and retain the rest for future relevant contexts or the optional suggestions view.

A simple first banner might say: **Never miss your internet bill.** / You seem to pay around 35,000 RWF every month. / **Plan this payment**.

If evidence is stronger for a loan event, use the existing confirmation flow first. Do not prioritize feature discovery above an unresolved financial confirmation.

## 5. Home discovery banner

### 5.1 Placement

Add a dedicated discovery banner slot to `lib/app/home_screen.dart`. The proposed placement is **immediately below Quick send and above Recent transactions**, subject to checking the live layout and small-screen behavior.

Preserve existing sections and their order. Do not move payment quick actions, accounts, or Quick send to make room for discovery. Do not replace existing notifications or upcoming-payment information.

```text
┌─────────────────────────────────┐
│ tunga                         ◉ │
│ Net worth                       │
│ 2,450,000 RWF                   │
│                                 │
│ Existing payment quick actions  │
│                                 │
│ Accounts                        │
│ [ Existing account cards ]      │
│                                 │
│ Quick send                      │
│ ○    ○    ○    ○    +           │
│                                 │
│ ┌─────────────────────────────┐ │
│ │ ↻ Never miss your bill    × │ │
│ │ You pay around 35,000 RWF   │ │
│ │ for internet each month.    │ │
│ │ Plan this payment          ›│ │
│ └─────────────────────────────┘ │
│                                 │
│ Recent transactions             │
│ Existing activity rows          │
│ Existing upcoming payments      │
│                                 │
│ Existing bottom navigation      │
└─────────────────────────────────┘
```

This is a schematic, not a pixel-perfect replacement for the current Home screen.

### 5.2 Banner component contract

The slot is a stable location in the screen composition, **not a permanently visible banner**. When no candidate is eligible, no space is reserved. Do not show a generic advertisement, skeleton, empty card or congratulatory message merely to fill the slot.

Each banner contains:

- A small feature-relevant icon.
- A benefit-first title (ideally one or two lines).
- A short reason based on observable data, with sensitive amounts hidden when the existing visibility/privacy setting requires it.
- One primary CTA that opens a relevant prefilled review or creation flow.
- An accessible close/dismiss affordance; provide explicit snooze and not-applicable actions through a small menu or the review screen when appropriate.
- An optional low-emphasis `View suggestions` action only when multiple eligible candidates exist; keep it out of the primary CTA path.

Use a compact flat surface, existing design tokens, restrained accent color and normal text scaling. Avoid bright promotional gradients, stacked cards, badges, mandatory modal tours and animated carousels. The banner must work in light and dark mode, with large accessibility text and screen readers. Do not truncate the CTA or overlap other Home sections.

### 5.3 Rotation and frequency

- At most one discovery banner is rendered on Home at any moment.
- Do not automatically rotate banners on a timer, swipe or animate through a queue. Keep the current candidate stable while Home is visible unless it is resolved, dismissed, expires or becomes invalid.
- Default: at most one new unsolicited Home suggestion in a rolling 24-hour window (including after first import). A user can deliberately browse other suggestions without waiting.
- A resolved or dismissed banner collapses. Do not immediately replace it with the next unsolicited candidate in the same visit; honor the frequency limit. If a higher-priority actionable confirmation appears, use its existing confirmation surface.
- Default snooze: seven days. Explicit rejection persists until a material change in evidence, or until the user explicitly resets discovery preferences. `Not applicable` persists until the user revisits that answer or strong new evidence contradicts it; do not repeatedly prompt based on unchanged data.
- No discovery push notifications by default. Do not increment the existing service-notice or financial-confirmation unread count for generic suggestions.
- Provide `Settings → Suggestions` (final label/location to follow existing settings conventions) to enable/disable discovery banners and manage optional suggestion preferences. Disabling discovery must not disable existing financial confirmations, manual feature access, recurring calculations or To Spend.

### 5.4 Optional suggestions view

Provide an on-demand view reachable from the Home banner's secondary action and, if useful, More. No new main navigation tab. Show currently actionable candidates grouped by purpose, with the reason, CTA and dismiss/snooze controls. Do not display a long task checklist during onboarding. This view is optional for the first release if the Home slot and contextual surfaces are sufficient.

## 6. Discovery rules and feature-specific journeys

The thresholds below are initial, configurable engineering defaults for beta evaluation, not claims about ideal user behavior. Rule thresholds must be centralized and testable. A rule should consider data quality, source evidence, freshness, currency, existing records and dismissal state before proposing an action.

| Rule | Initial trigger | Destination / expected result | Suppression and safeguards |
|---|---|---|---|
| Save beneficiary | ≥3 posted successful payments to same reliably identified unsaved destination | Prefilled beneficiary form; link via existing matching rules | Exclude own-account transfers, duplicates, uncertain or masked-only identities; avoid duplicating current post-payment save prompts |
| Recurring expense | Existing recurring-cost detector, initially ≥3 sufficiently consistent complete monthly observations | Prefilled planned-payment form, frequency, amount, date and category review | No duplicate existing plan; no assumed obligation; preserve original transactions |
| Recurring income | ≥2–3 consistent incoming observations, credible sender and timing | Prefilled expected-income plan | Exclude internal transfers, refunds, loan payouts, ambiguous deposits; confirm income type, amount and recurrence |
| Financial month | User confirms a recurring income pattern | Existing month-start setting | No automatic cycle change; explain effect on budgets and insights, honor existing cycle semantics |
| Budget | ≥1 meaningful completed financial cycle, adequate category coverage; prefer ≥3 cycles for a stable baseline | Existing budget form, categories/group, currency and editable limit | No duplicated category membership; show history coverage; never force reductions or infer essential status without review |
| Loan | Recognized provider loan evidence or user identifies repayment/payout | Existing loan review/create/link flow | Reuse existing To confirm for high-confidence evidence; no automatic principal, interest or maturity inference |
| Savings goal | Repeated confirmed transfers to known savings accounts, or explicit user interest | Existing goal form, optional funding step | Transfers do not imply a goal; no automatic allocations; respect eligible accounts and unreserved balances |
| To Spend readiness | First meaningful visit or relevant unresolved information | Targeted missing-information action inside To Spend | Preserve current financial calculation; unknown liabilities and incomplete account coverage are not zero |
| Merchant convenience | Repeated successful payments to reliably identified merchant | Save merchant beneficiary or enable existing optional Remember places | No inferred historical coordinates; never prompt for location permission out of context |
| Account discovery | Supported evidence identifies untracked account | Existing New accounts review | Existing account discovery wins; no duplicate Home suggestion or account creation |
| Advisory discovery | Required financial evidence is sufficiently complete for a specific recommendation | Existing insight or future advisory review flow | No numeric advice from insufficient, stale or contradictory data; advisory implementation deferred |

### 6.1 Recurring expenses

Example: `Never miss your internet bill` — `You seem to pay around 35,000 RWF each month.` CTA: `Plan this payment`.

Show the observed dates and amounts in the review. Prefill the existing planned-payment form with a title, payee, estimated amount, currency, category, frequency and next due date only where supported. Let the user correct all inferred fields, add a reminder, or reject the pattern. When no reliable next due date can be derived, ask the user rather than fabricating one.

Use the existing recurring-cost detection in Insights Progress and its `Plan it` flow. Make both Home and Insights share a candidate identity so saving or dismissing in one place is reflected everywhere. Preserve the existing ability to use the Insights recurring view manually.

### 6.2 Recurring income and cycle

Example: `Plan around payday` — `We noticed similar incoming payments near the 25th.` CTA: `Review regular income`.

Confirm whether the income is recurring, its source, approximate amount, currency and expected timing. Ask whether the user wants to align their financial month with payday only after they confirm the income pattern. A change to the cycle is a separate, deliberate setting action; do not silently rewrite historical budget periods.

Expected income must remain excluded from available balances and To Spend until received, under the existing calculation contract.

### 6.3 Budgeting

Example: `Set a food budget` — `You've spent an average of 180,000 RWF over the last three complete months.` CTA: `Set a limit`.

Show observed spending by cycle, currency and category, and an editable proposed limit. If only one complete cycle is available, clearly label the single-cycle basis; do not present it as a three-month average. An initial suggestion may equal the historical baseline; do not assume all users want to cut spending.

Use the existing budget category/group model, historical versioning and overlap restrictions. Let the user choose essential versus discretionary with plain-language explanation: essential spending is money they need to preserve; discretionary spending is a limit they prefer to observe. Confirm any association with planned payments through the existing budget rules to avoid double counting in To Spend.

### 6.4 Loans

Example: `Keep track of your loan` — `This payment appears to be a loan repayment.` CTA: `Review loan`.

If the existing evidence-driven confirmation can handle the event, direct the user there instead of introducing a parallel loan classifier. If a loan needs creating, collect the minimum required fields using the existing form and validation. Progressively request lender/name, outstanding balance, installment amount, next due date, interest rate and maturity when relevant.

If current domain models require a field that the user does not know, retain an unposted draft or postpone creation rather than inserting a fabricated zero or amount. Any change to support partially specified loans must be explicitly designed, migrated and tested before allowing such records to affect net worth, loan progress or To Spend. Do not treat repayment amount as principal unless supported by existing rules/evidence.

### 6.5 Savings goals

Example: `Give your savings a purpose` — `You've moved money into savings several times.` CTA: `Create a goal`.

Offer optional purposes such as emergency fund, education, home, travel or another user-defined purpose. Ask for target and optional date. Allocating existing funds is a separate explicit step through the existing funding flow. Never reserve an amount solely because a user accepted a discovery banner or transferred money to savings in the past.

### 6.6 Beneficiaries and merchants

Example: `Pay this recipient faster next time` — `You've paid them four times.` CTA: `Save recipient`.

Offer in the payment confirmation/transaction detail screen and Home when appropriate. Use stable destination identifiers and the beneficiary book's existing matching logic. If payment details include only an ambiguous masked identifier, do not propose an incorrect destination. Merchant place discovery may introduce the existing optional location feature during a relevant future merchant payment, but cannot infer where historical payments happened.

### 6.7 Empty states and organic discovery without history

Improve first-use empty states where needed: Budgets (`Give your money limits`), Goals (`Make plans happen`), Loans (`Know what you owe`), Planned payments (`Stay ahead of bills`). Each should explain the practical benefit, provide a direct creation action and show relevant detected evidence when available. Reuse existing components; do not replace functioning empty states gratuitously.

For users with manual tracking only or insufficient history, allow direct creation and occasional contextually relevant educational prompts (for example, when first opening To Spend). Do not invent spending patterns. No generic unsolicited Home banner is required when there is no useful candidate.

## 7. Other discovery surfaces

| Surface | Behavior |
|---|---|
| Home | One ranked compact banner; general financial enrichment and convenient next action |
| Transaction details and payment confirmation | Context-specific beneficiary, recurring-payment or loan review after the transaction is safely recorded |
| Insights Month/Trends/Progress | Budget opportunities, recurring costs, goals and progress-related actions; reuse existing Plan it flow |
| To Spend | Explain estimate quality and provide targeted actions for missing information |
| More | Preserve direct access; optionally expose an on-demand Suggestions entry |
| Notifications | Keep existing provider notices, new accounts and actual financial confirmations; no promotional suggestions in the default unread count |

A candidate has one lifecycle across all surfaces. Contextual placement may bypass the Home frequency cap when the user intentionally opens a relevant screen, but explicit dismissal, not-applicable state and snooze apply everywhere unless the user deliberately requests a review/reset.

## 8. Discovery engine architecture

Introduce a dedicated `lib/discovery/` module, adapting file boundaries to the existing code style:

```text
lib/discovery/
  discovery_types.dart        # Candidate, evidence, lifecycle, action and surface types
  discovery_engine.dart       # Orchestration and evaluation scheduling
  discovery_store.dart        # Encrypted persistent lifecycle and exposure state
  discovery_rules.dart        # Rule contract and initial threshold configuration
  discovery_ranking.dart      # Eligibility, ranking, suppression and surface selection
  financial_readiness.dart    # Completeness assessment, not financial scoring
  discovery_actions.dart     # Prefilled navigation and resolution handling
  discovery_widgets.dart     # Home banner and reusable contextual components
  rules/                     # Feature-specific detectors/adapters
```

### 8.1 Separation of responsibilities

- **Evidence reader:** obtains bounded read-only snapshots from existing services. No direct financial writes.
- **Rules:** pure or deterministic computations over a snapshot; produce candidates, explanations, confidence/evidence quality and action payload references.
- **Policy and ranking:** decide eligibility, freshness, conflict resolution and display priority. No UI dependencies.
- **Store:** persists lifecycle, user decisions and exposure metadata, preferably minimal references rather than duplicating financial data.
- **UI adapter:** selects one eligible candidate for the relevant surface and opens an existing flow.
- **Domain services:** remain the sole authority for creating or modifying financial records. Accepting a suggestion is not a ledger posting.

Use typed models, stable enum wire values and existing dependency-injection patterns. Avoid introducing a new state-management framework solely for discovery.

### 8.2 Candidate model

Proposed fields (final schema design must follow current migrations and backup conventions):

- `id` / stable deduplication key derived from rule + canonical subject + applicable scope/cycle where appropriate.
- `ruleKind`, `ruleVersion`, `subjectRef`, `currency` where relevant.
- Evidence references and minimal summary metadata; do not store raw SMS, redundant transaction records or plaintext account identifiers unnecessarily.
- `evidenceFingerprint` representing the material facts used by the rule, stable across re-imports and app restarts.
- `confidenceBand`, `coverage`, `firstDetectedAt`, `lastEvaluatedAt`, `expiresAt` where appropriate.
- `state`, `lastPresentedAt`, `snoozedUntil`, `dismissedAt`, `resolutionRef` where appropriate.
- Typed `actionKind` and references needed to reconstruct a fresh prefilled form.

Persist discovery state in the existing SQLCipher database or equivalent existing encrypted storage convention. Do not create a parallel unencrypted database. Add a schema migration only after checking the actual current version. Ensure encrypted backup/restore, upgrade, rollback and data deletion behavior are intentionally designed; preserve user dismissals where the existing backup contract supports restoring settings. Recompute derived candidates from restored canonical data rather than trusting stale cached amounts.

### 8.3 Evidence and financial correctness

- Use canonical posted transactions, respecting transaction evidence, reversal/refund semantics, archived account/category handling and the current financial reporting contract.
- Exclude or defer unresolved/ambiguous captures, pending/failed/cancelled payment intents and unreliable recipient matches; never treat a dial attempt as money movement.
- Exclude internal transfers from income/expense inference; use explicit transfer evidence for savings behavior.
- Avoid counting loan payouts as ordinary income or lending/repayments as ordinary spending where existing ledger classifications say otherwise.
- Do not combine native currency amounts without appropriate existing FX conversion and freshness checks. Use integer minor units and existing money formatting.
- A missing or partial import window does not prove that no expense or obligation exists.
- Re-evaluate stale candidates after reversal, correction, relinking, account/category archival, budget changes or restored data.
- Validate a candidate again when its CTA is opened and before committing any related record. If evidence has changed, update the draft or explain why the suggestion is no longer available.

## 9. Suggestion lifecycle, ranking and scheduling

### 9.1 Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Detected
    Detected --> Eligible: evidence and policy satisfied
    Eligible --> Presented: eligible surface renders
    Presented --> InReview: CTA selected
    InReview --> Resolved: domain service saves successfully
    InReview --> Eligible: user exits without saving
    Eligible --> Snoozed: user postpones
    Presented --> Snoozed: user postpones
    Presented --> Dismissed: user rejects
    Presented --> NotApplicable: user says it does not apply
    Snoozed --> Eligible: cooldown elapsed and still valid
    Dismissed --> Eligible: material new evidence or explicit reset
    NotApplicable --> Eligible: explicit review or strong contradictory evidence
    Eligible --> Resolved: existing record satisfies candidate
    Presented --> Resolved: independently completed
    Eligible --> Expired: evidence invalid or stale
    Presented --> Expired: evidence invalid or stale
```

Implementation may model exposure separately from lifecycle so that repeated renders do not mutate financial or suggestion state unnecessarily. Define all transitions, including dismissal from a review or suggestions view, and ensure they are idempotent. Mark resolved only after the domain write succeeds or an equivalent existing record is verified. A failed save or backed-out form is not a completion.

### 9.2 Ranking

Use a deterministic ranking policy based on evidence quality, practical user benefit, timeliness, current screen, setup effort, readiness improvement and prior exposure. Do not use a black-box financial score or reward unnecessary feature adoption.

Suggested priority tiers:

1. Existing actual financial confirmations use their existing dedicated surfaces and take precedence over discovery.
2. High-confidence, timely commitment discovery (for example a recurring bill due soon).
3. High-confidence convenience or financial planning suggestions with low setup effort.
4. Lower-confidence or educational opportunities, normally only in the relevant screen.

Provide stable tie-breaking (for example rule priority, then candidate key) to prevent banners from flickering between candidates. Do not show duplicate candidates for the same underlying action. If a loan repayment and a generic recurring-cost rule identify the same payment series, prioritize the loan-specific review and suppress the generic duplicate when appropriate.

### 9.3 Evaluation triggers

- After historical import or restore reaches a consistent checkpoint.
- After account discovery is accepted/rejected and relevant account changes.
- After relevant posted transaction batches, confirmations, reversals and corrections.
- After beneficiary, planned payment, budget, loan or goal changes.
- After relevant category corrections or category-habit updates.
- At financial cycle boundaries and on app resume only if stale or dirty.
- On explicit request from the user to review or refresh suggestions.

Coalesce bursts and debounce expensive work. Use dependency-aware invalidation and bounded lookback windows; do not run the full engine on every SMS, UI rebuild, frame or navigation event. Perform snapshot extraction safely, then move expensive pure analysis off the UI thread where justified by profiling. No external network call is required for discovery. Display results asynchronously without blocking Home.

## 10. Financial readiness and To Spend

Financial readiness describes what Tunga knows, not the user's financial health, discipline or creditworthiness. Use per-domain state such as `unknown`, `partial`, `known`, `notApplicable` and `stale`; avoid arbitrary user-facing completion percentages.

| Domain | Readiness evidence / user action |
|---|---|
| Accounts and balances | Known tracked accounts, current recorded balances, known gaps and user review of coverage |
| Income | Confirmed recurring income where applicable; future income remains excluded from spendable cash |
| Commitments | Upcoming and overdue plans; user review of obligations outside recorded data |
| Loans and liabilities | Known debt information or explicit no-loans review; no assumption from absence |
| Essential budgets | Existing essential budget configuration and category coverage, or explicit review of actual needs |
| Goals | Known allocations or explicit no-goal review; no automatic allocation |
| Safety cushion | Configured per-currency cushion, including explicitly chosen zero if supported by current model |
| FX/data quality | Relevant rates and freshness, incomplete transactions and other existing calculation issues |

Integrate readiness guidance into `to_spend_view.dart`. Example: `Make this estimate more useful` with one or two specific next actions, such as `Review your upcoming bills` or `Set a safety cushion`. A user may explicitly indicate that a domain is not applicable. Allow answers to be revisited when circumstances change.

**Important:** readiness is a separate metadata layer. Do not replace or weaken `loadToSpend()` or its existing issue handling. A user saying `I have no essential budgets` or `I have no loans` does not automatically resolve a real financial calculation issue or prove that the estimate is safe. Preserve the existing provisional/unavailable behavior for missing cushions, essential budgets, FX rates, underfunded goals, possible overlaps and negative balances. Any future change to the calculation contract must be separately approved and regression-tested.

## 11. Future advisory integration (separate milestone)

Once discovery and readiness are established, use available information to gate different levels of advisory:

| Available information | Example output |
|---|---|
| Reliable recorded transactions | Observed spending patterns and unusual changes |
| Sufficient categorized spending history | Category trends and budget opportunities |
| Confirmed planned payments | Upcoming commitments and reminders |
| Budgets and goals | Spending pace and progress toward targets |
| Loans, reliable To Spend and sufficient commitment coverage | Potential additional loan repayment amount, subject to loan terms |

A future advisory engine must use a conservative forward cash-flow model, validate affordability against actual committed payments and essential needs, consider fees/early repayment terms, preserve safety cushions and goal allocations, and avoid treating missing data as zero. Current-month To Spend alone does not establish affordability beyond the current cycle. No automatic execution of recommendations. If inputs are missing, present a targeted enrichment action rather than an unsafe numeric recommendation.

Discovery is rule-based and local. A generative model is not necessary to detect or present these patterns.

## 12. Privacy, accessibility and performance

- Keep pattern analysis, candidate data, user decisions and readiness on the device within existing encrypted storage.
- Never send SMS, payees, balances, transaction evidence, inferred loan information or goals to an external service for discovery.
- Respect amount-hiding and app-lock behavior in all discovery surfaces, including previews, accessibility labels and any future notifications. Avoid sensitive details on lock screens.
- No external analytics dependency. Collect only local aggregate diagnostic events if needed for beta, with a deliberate opt-in mechanism before sharing any diagnostics externally. No raw financial content in logs or crash metadata.
- Respect existing permission controls. Discovery does not request additional SMS, notification, contacts or location permissions outside the existing purpose-specific flows.
- Follow existing theme, responsive layout, semantic labels and contrast conventions. Test both themes, larger fonts, small screens and accessibility navigation.
- Establish an import and Home performance baseline before changes. Benchmark the analysis against a representative six-month dataset and a larger stress dataset; avoid adding synchronous financial queries to widget builds. Define measured performance budgets against the baseline rather than inventing device-independent latency promises.

## 13. Implementation milestones

Implement in order. Each milestone must remain independently usable and pass current CI before proceeding. Do not ship partial discovery behavior that bypasses financial safeguards.

### M1 — Discovery foundation and Home banner

- [ ] Audit existing feature prompts and determine which to reuse; document the import completion hook and existing query/refresh patterns.
- [x] Implement typed candidate, evidence, lifecycle, ranking and exposure contracts.
- [x] Implement encrypted persistence and migration/backup behavior; test restart and restore.
- [x] Implement the dedicated collapsible Home banner slot below Quick send, preserving existing layout and navigation.
- [x] Wire real CTA, snooze, dismiss and disable behavior with accessibility and hidden-amount support.
- [x] Integrate one real low-risk discovery rule (e.g. recurring cost using the existing detector or repeated unsaved beneficiary); no mock banner in production.
- [x] Test that no eligible candidate means no banner or empty gap, and that Home/payment flows remain usable with discovery off.

**Exit criteria:** a real candidate can appear, be reviewed, dismissed, snoozed and resolved without duplicate exposure or financial side effects.

### M2 — First-install import and early feature discovery

- [x] Integrate the initial non-blocking analysis after committed historical import completion.
- [x] Support manual entry, notification-only use, interrupted/resumed import, repeat import and restored backups.
- [x] Implement incremental invalidation and stable deduplication across imports and restarts.
- [x] Implement beneficiary, recurring expense and recurring income rules, with prefilled existing flows.
- [x] Introduce payday-related cycle review only after income confirmation.
- [x] Integrate contextual prompts in transaction details and Insights, sharing candidate state.
- [x] Improve relevant empty states without adding onboarding questions.

**Exit criteria:** a first-time user with sufficient historical evidence can receive a relevant Home banner on their first session without waiting days or completing extra setup. Multiple detections result in one banner, with no unsolicited creation of records.

### M3 — Financial enrichment

- [ ] Implement budget opportunities using complete-cycle history and existing budget constraints.
- [ ] Reuse loan evidence/confirmation flows and safely support progressive information collection.
- [ ] Implement savings goal discovery without automatic allocations.
- [ ] Implement merchant/recipient convenience suggestions, respecting current permissions and existing prompts.
- [ ] Add an optional on-demand Suggestions view if beta UX warrants it.
- [ ] Add contextual actions in relevant feature empty states.

**Exit criteria:** users can naturally discover and configure financial management features through existing forms; unknown data is represented accurately and no financial domain invariants are weakened.

### M4 — Financial readiness and To Spend guidance

- [ ] Implement per-domain readiness and review/not-applicable state.
- [ ] Add targeted missing-information actions to To Spend.
- [ ] Keep the current To Spend calculation and all provisional/unavailable safeguards unchanged.
- [ ] Re-evaluate readiness after relevant changes and ensure answers can be revised.
- [ ] Validate financial calculations remain identical for equivalent canonical financial data with discovery enabled or disabled.

**Exit criteria:** users understand why their estimate is incomplete and can improve it with relevant, optional actions. Discovery metadata cannot create false financial certainty.

### M5 — Advisory foundation integration (separately scoped)

- [ ] Define recommendation-specific readiness requirements and data-quality gates.
- [ ] Introduce missing-input guidance for future advisory actions.
- [ ] Produce a separate implementation plan for financial advisory, including extra loan repayment and multi-period affordability simulation.

**Exit criteria:** the discovery layer can safely introduce prerequisites to advisory without making unsupported financial recommendations.

### M6 — Beta validation and optimization

- [ ] Test with payments-only users, users with imported history, manual trackers, users without loans and users managing multiple currencies.
- [ ] Tune eligibility thresholds, ranking, copy, frequency, snooze behavior and first-use placement based on feedback.
- [ ] Profile import, Home refresh, query costs and scrolling/animation performance.
- [ ] Review privacy, accessibility, migration and backup behavior before release.

## 14. Test plan and acceptance scenarios

Add unit, widget and integration tests consistent with existing Tunga test conventions. Do not claim the existing test suite passes until it has actually been executed.

| ID | Scenario | Expected result |
|---|---|---|
| D01 | Fresh install, six months of valid history | Initial analysis runs once after the committed batch; relevant candidates generated without extra onboarding questions |
| D02 | Initial import finds multiple useful patterns | One ranked Home banner; other candidates remain available for later/contextual review |
| D03 | No history or insufficient evidence | No fabricated patterns; Home slot collapses; manual access remains |
| D04 | Notification-only or denied message access | No historical import claim; discovery works from future/manual recorded data |
| D05 | Partial, interrupted or resumed import | No false complete-cycle claims; idempotent rerun after completion |
| D06 | Repeat import or restart | No duplicate candidates, duplicate posting or reset of persisted dismissals |
| D07 | Existing matching budget, plan, beneficiary or loan | Candidate suppressed or resolved; no duplicate financial record |
| D08 | Payment pending, failed, cancelled or ambiguous | Not treated as successful spending or eligible recipient evidence |
| D09 | Transaction reversed, corrected or recategorized | Affected candidates invalidated/recomputed; stale CTA cannot save old inference silently |
| D10 | Own-account transfer or refund | Not mistaken for salary or recurring expense |
| D11 | Multiple currencies / missing FX | Native-currency rules and existing conversions respected; no unsafe consolidated estimates |
| D12 | Sparse or partial spending history | No misleading average or budget suggestion presented as complete |
| D13 | Loan repayment with unknown principal/rate | No fabricated loan balance or interest; existing validation preserved |
| D14 | Goal suggested after savings transfers | No funds reserved without explicit successful funding action |
| D15 | CTA opens, user cancels or save fails | No resolution or financial side effect; suggestion remains eligible according to policy |
| D16 | Snooze, reject or not-applicable | Suppression persists across Home, other surfaces, restart and supported restore; unchanged evidence cannot recreate it |
| D17 | Home banner resolved/dismissed | Collapses; no automatic immediate replacement in same visit; cap respected |
| D18 | User explicitly opens relevant feature | Manual feature access unaffected by discovery settings or Home cap |
| D19 | Discovery disabled | No discovery banners; existing financial confirmations and all financial functionality remain available |
| D20 | User hides amounts, locks app, changes theme or text size | No sensitive amount leakage or inaccessible/overflowing banner |
| D21 | Existing financial confirmation and discovery compete | Existing confirmation retains priority and unread count semantics |
| D22 | Accept budget/plan via suggestion | Existing constraints, cycle versioning and essential-budget overlap logic remain intact |
| D23 | Equivalent ledger data, discovery on/off | Same balances, postings, net worth, To Spend and existing financial reports |
| D24 | Restore backup containing discovery preferences | Supported preferences preserved; stale candidates recomputed and no surprise onboarding replay |
| D25 | Six-month bulk import performance | No per-SMS full scan, no blocking Home/payment, measured overhead compared to baseline |
| D26 | Same candidate displayed on different surfaces | Shared lifecycle and deduplication; action in one surface resolves/suppresses all others |
| D27 | User marks a domain not applicable | Readiness answer persists; actual calculation warnings are not improperly cleared |
| D28 | Future recommendation lacks required inputs | Missing-information action instead of unsupported numeric recommendation |

Run formatting, analyzer, existing unit/widget suites and relevant Android integration tests. Use disposable test devices/data for encryption and destructive migration/restore testing. Verify that any native or schema change is compatible with the actual release/patch strategy; do not assume it can be shipped via an OTA patch without checking compatibility.

## 15. Beta success metrics

Prefer controlled user testing and local aggregate diagnostics initially. Compare baseline and discovery-enabled cohorts where feasible.

- Time to first meaningful financial insight and time to first payment.
- Percentage of eligible first-install users receiving a useful discovery banner after import.
- Suggestion impressions, CTA opens, confirmed saves, snoozes and dismissals by rule (not sensitive content).
- Form abandonment and successful feature setup through discovery versus manual navigation.
- User-reported relevance, annoyance and understanding of why a suggestion appeared.
- Discovery-driven adoption of planned payments, budgets, loans and goals where applicable.
- To Spend readiness improvement and correct handling of provisional/unavailable states.
- Import and Home performance, crash/regression rates and payment completion behavior.
- Seven- and thirty-day retention, without assuming correlation proves causation.

Do not optimize acceptance at the expense of user autonomy, data accuracy, privacy or payment speed. A dismissed irrelevant suggestion is a valid user outcome, not a failure to complete their profile.

## 16. Implementation instructions for the coding agent

1. Read this plan, inspect the current repository and existing related plans/tests, and identify the actual schema version and lifecycle integration points. Report any conflicts or already-implemented items before changing them.
2. Use the current financial domain APIs and UI design system. Do not introduce duplicate ledger calculations, rewrite payment flow, change To Spend semantics, or add cloud/AI dependencies.
3. Implement milestone by milestone, updating the checkboxes and documenting deviations with reasoning. Keep changes narrowly scoped and reversible.
4. Start with the persistent discovery foundation and Home banner, but ship the post-import workflow with the first meaningful discovery release (M1 + M2). A banner without useful detection is not a finished user feature.
5. Use synthetic fixture data, including a realistic six-month initial import dataset and cases with no usable history. Never include actual financial SMS or personal transaction data in tests.
6. Validate all relevant financial invariants and run the current CI checks before reporting completion. Report actual test results and any unresolved risks rather than claiming completion from file existence.
7. Preserve the user's ability to ignore, disable or manually access any discovered capability.

## 17. Open decisions and limitations

- The proposed banner position (below Quick send, above Recent transactions), frequency cap, snooze duration and detector thresholds are starting defaults; validate them with actual Home layouts and beta users.
- Confirm how the existing importer signals completion, handles resumed batches and exposes coverage; the plan does not prescribe a new importer or claim these hooks already exist.
- Confirm which loan fields can be optional in the existing model; use drafts or defer creation where a safe incomplete record is not supported.
- Confirm current backup policy for non-financial preferences and align discovery persistence accordingly.
- The repository was inspected for relevant source paths and selected implementations, not compiled or runtime-tested for this plan. No code changes are included in this document.

**Definition of success:** A user can install Tunga to make payments, immediately benefit from imported history where permitted, and discover the next useful financial feature at the right time through a single unobtrusive Home banner or a relevant contextual action — without completing an upfront financial questionnaire or compromising the accuracy of their records.

## 18. Implementation status

### First piece (agreed cut-down scope)

Agreed with the product owner on 2 December 2026: a cut-down first version rather than the full M1 and M2.

- `discovery_suggestions` table (schema v36) holds only the person's answers: shown, snoozed (7 days), dismissed, done. Suggestions are recomputed from the records on each look, so a restore needs no cached amounts. The table is inside the encrypted database, so backups carry it.
- `DiscoveryBook` (`lib/discovery/discovery_book.dart`) picks the one Home suggestion: the one showing stays until answered; otherwise the most important unanswered one, at most one new one every 24 hours. That applies on the first day too, so only the most important shows when several are found.
- First rule: a payment made about the same each month and not yet planned, from the existing Insights detector (`loadProgress`), biggest first. `RecurringCost` gained a stable `payeeKey`. The CTA opens the existing plan form, pre-filled; saving marks the suggestion done.
- Home banner below Quick send, collapsing when there's nothing to show. Its close button offers "Remind me later" or "Don't suggest this". Amounts follow Hide balances.
- Settings → Money → Suggestions turns the banner off.
- After setup, when texts can be read and there's an account, a "Getting ready" screen ("You're ready to start using tunga.") covers the past-text import and the first look for suggestions, for at least 2.4 seconds. "Start now" leaves it running in the background.

### Deviations

- Lifecycle is four stored states, not nine; no evidence fingerprint or rule version yet. A dismissed suggestion stays dismissed even if the evidence changes.
- Ranking is the order rules produce, not the four priority tiers.
- Dismissing on Home doesn't hide the cost from Insights' Recurring list: that list is a factual list with a monthly total, and hiding entries would change the total. Planning it in either place removes it from both.
- The rules run synchronously on the UI isolate, as Home's other queries do; profile before moving them off it.

### Second piece

- Regular income: money received from the same sender in at least 3 of the last 4 whole months, within 20% of the usual amount, without active planned income of that name. It reuses the Insights detector (`spotRegularIncome` beside `loadProgress`), so own-account moves, loan payouts, money paid back and refunds don't count. The CTA opens the plan form set to Income, with the amount and the next usual day filled in.
- Payday month: after that income plan is saved, if the income usually arrives between the 25th and the 28th and months start on the 1st, a dialog offers starting months on the 25th. The month-start setting only has the 1st and the 25th, so income on other days gets no offer.
- Save recipient: a Rwandan phone number sent money at least 3 times in the last 90 days, not linked to a beneficiary and not saved for anyone (archived included). Reversed payments, airtime and masked numbers don't count. The CTA opens the beneficiary form with the name and number filled in. Merchant codes and bank accounts are left out, since the form can only start with a phone.
- Order: regular income, then regular payments (biggest first), then numbers paid often. Still one at a time, at most one new one a day.

### Third piece (finishes M2)

- On a transaction's details: the suggestion about it, if one is open (saving who a payment went to, or planning the regular payment or income it's part of), below the receipt. It skips Home's one-a-day limit, since the person opened it, but respects Remind me later, Don't suggest this and the Suggestions setting (`DiscoveryBook.isOpen`). Planning income here doesn't offer payday months; Home does.
- Insights: Plan it on a spotted cost settles Home's suggestion for it.
- Empty states: Budgets "Give your money limits", Goals "Make plans happen", Loans "Know what you owe", Planned "Stay ahead of bills", each with a line on what it's for. With no plans, Planned also shows the most important regular payment or income spotted, ready to plan. No budget, goal or loan rules exist yet, so those show no evidence.
- Sources and restarts: suggestions are worked out afresh from the records on each look and keyed by payee or number, so typed-in payments count like texts, a repeated import (same idempotency keys) changes nothing, and a restored backup brings its answers with it. There's no incremental invalidation; that waits on profiling.

### Next piece

The product owner is using M2 on a phone for a few days first. Then: budgets from completed months (M3).
