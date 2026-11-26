# tunga — Feature Implementation & Startup Readiness Audit

**Audit date:** 20 November 2026 (Africa/Kigali)  
**Reviewed revision:** 19f851e898899cc9db0471ae02574e424bc42d1a — Release 0.49.1  
**Application version:** 0.49.1+112. **Database schema:** 26.  
**Scope:** Android application, financial logic, persistence, native bridges, existing tests, release definitions, and project/launch documents.  
**Change policy:** Audit only. No application code, financial records, devices, releases, or settings changed.

## 1. Executive Summary

tunga has substantial connected implementations of its core financial features. It is not a collection of placeholder screens: forms call persistent services, posted movements reach a balanced ledger, payments have a separate state machine, and Insights reads actual records. The product now extends beyond its original MVP into planned income, loans, historical Insights, merchant places, QR scanning, encrypted backups, and signed Dart updates.

**Private-beta assessment: not ready for unconditional onboarding of external, payment-enabled users on the evidence of this audit.** First resolve or conclusively refute the P0 source findings concerning SMS retry acknowledgement, wallet-provider eligibility, and restore consent, then obtain fresh isolated test and physical-device evidence. This is a release-gate recommendation, not a claim that every normal path is broken.

Six functional gaps survived independent source rechecks:

| ID | Source-supported issue | Priority |
|---|---|---|
| F-01 | SMS batch acknowledgement can advance despite a recognized text failing to persist | P0 |
| F-02 | Editing a wallet's displayed provider can leave its payment funding provider inconsistent | P0 |
| F-03 | A validated restore is armed before final replacement consent and can apply after an interruption | P0 |
| F-04 | BKCardalert is excluded from the notification-only ingestion path | P1 |
| F-05 | Progress can present a recurring-cost total after silently excluding missing-FX costs | P1 |
| F-06 | Progress's payoff month treats a full installment as principal and assumes subsequent consecutive months | P1 |

These are **source-supported functional defects with dynamic reproduction outstanding**. They are not demonstrated security exploits. No real payment was initiated, and no claim of an actual wrong debit or irrecoverable data loss is made.

### 1.1 Evidence and verification limits

- **Code inspection:** UI navigation, service calls, database writes, validation, error paths, and representative existing tests were traced. Each of the six findings received an independent source recheck.
- **Automated results:** **NOT RUN** in this audit. The inventory contains 97 Dart test files, one device integration-test file, and two Kotlin unit-test files declaring 14 native test methods. Counts are an inventory, not a pass count.
- **Why no target execution:** available tools did not establish all required isolation controls together: no external network, an empty allowlisted environment, read-only original source/toolchain, scratch-only writes, and explicit resource/time limits. Dependency downloads, real-device test installs, financial calls, and release operations were therefore not attempted.
- **Security coverage:** bounded source review only. The formal quick security workflow remains incomplete: its coverage validator could not operate with the required no-follow/nonblocking file protection on this Windows toolchain. No penetration-test, dependency-vulnerability clearance, clean-security, or complete attack-surface claim is made. No compatible prior machine-readable security coverage ledger was located.
- **Prior observations:** the 19 November catch-up observed a published 0.49.1 release, a matching local APK checksum, and hosted jobs blocked before execution. Those are dated observations, not fresh 20 November runtime or billing checks.

### 1.2 Status interpretation

The requested statuses are used conservatively. **NOT VERIFIED** means a connected source implementation was found, but current runtime acceptance has not been established. **PARTIAL** means a concrete source gap or incomplete requested capability was identified. **NOT IMPLEMENTED** means no production implementation was found in the reviewed paths. **BLOCKED** describes an external gate whose resolution is not established.

No feature is awarded **IMPLEMENTED** merely because a screen exists or a test has been written. The following tables distinguish implementation evidence from release acceptance; absence of a fresh pass is never silently converted into success.

The reviewed tracked worktree was clean. Pre-existing, untracked marketing/ and playstore/ directories contain launch drafts and generated media; they are not automatically part of the committed release.

## 2. Feature Verification Matrix

| Feature | Expected scope | Status | Evidence | Missing components / verification | Priority |
|---|---|---|---|---|---|
| Account management | Create, view, edit metadata, archive, types, balances, currencies | PARTIAL | [AccountFormScreen._save](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/accounts/account_form_screen.dart:103) → [Ledger.createAccount/updateAccount](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:114) | F-02 provider/funding consistency; fresh persistence and UI regressions | P0 |
| Transaction management | Record, categorize, metadata edit, transfer, correct, prevent duplication | NOT VERIFIED | [Ledger posting/correction services](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:1108); [sealed-ledger constraints](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/data/database/schema_v1.dart:180) | Source paths present; fresh tests pending. Destructive financial edit/delete deliberately absent | P0 validation |
| Beneficiary management | Create/edit/view, multiple destinations, archive, repeat payments | NOT VERIFIED | [BeneficiaryBook](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/beneficiaries/beneficiary_book.dart:157); [destination picker](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/beneficiaries/destination_picker.dart:38) | Fresh regressions; permanent deletion deliberately absent | P0 validation |
| USSD initiation | Correct parameters, eligibility, errors, truthful states, confirmation | PARTIAL | [UssdRail](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/rails/ussd_rail.dart:52); [PaymentOrchestrator](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:238) | F-01/F-02; real-device acceptance remains NOT VERIFIED | P0 |
| Planned payments | Recurrence, upcoming/overdue, cancellation, settlement, accounts, reminders | NOT VERIFIED | [PlannedBook](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/planned_book.dart:27); [phone reminders](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/phone_reminders.dart:1) | Source-connected; fresh recurrence/settlement tests and native alarm checks pending | P0 validation |
| Loan tracking | Existing/new loans, balances, repayments, installments, progress | NOT VERIFIED | [LedgerLoans](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:24); [loan screens](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/loans/loans_screen.dart:1) | Fresh split/reversal/atomicity checks; cross-currency loan cases not established | P0 validation |
| Basic Insights | Actual income/spending, categories, dates, incomplete data | NOT VERIFIED | [loadInsights](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/insights_data.dart:45); [MoneyFigures](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/money_figures.dart:127) | Shared calculations present; fresh numerical/UI tests pending | P0 validation |
| Advanced financial Insights | Trends, comparisons, conditional outlook, debt analysis, health/advice | PARTIAL | [loadTrends](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/trends.dart:154); [loadProgress](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/progress.dart:108) | F-05/F-06; no broad health score/advisory engine; outlook is conditional, not forecasting automation | P1 / P2 |
| Advanced multi-account management | Per-currency balances, account summaries, transfers, FX | PARTIAL | [Money/parseAmount](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/currency.dart:25); [ExchangeRate](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/fx/exchange_rate.dart:10) | F-02; FX and persistence acceptance not freshly run | P0 / P1 |
| Reports and export | Transaction export, financial summaries, integrity, appropriate format | NOT VERIFIED | [DataExportScreen._export](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/export/data_export_screen.dart:131); [buildTransactionCsv](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/export/transaction_csv.dart:30) | CSV and in-app summaries present; native save/share and file integrity need fresh checks | P1 validation |
| Advanced planned-payment features | Recurring planning, upcoming obligations, cash-flow impact | PARTIAL | [StillDue](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/still_due.dart:153); [conditional month-end view](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/insights_screen.dart:767) | Deterministic expected-income/dues scenario exists; no general predictive engine | P2 |
| SMS import and automatic capture | Chosen senders, history, confirmation, durable retry, account finding | PARTIAL | [SmsHistoryImport](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/sms_history.dart:24); [MessageWatcher](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/provider_messages.dart:215) | F-01/F-04; dual-wallet/SIM routing and remaining card formats | P0 / P1 |
| Backup and recovery | Encrypted portable backup, consented restore, recovery/undo | PARTIAL | [stageRestore/applyStagedRestore](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/backup/backup.dart:57); [BackupScreen._restore](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/backup/backup_screen.dart:159) | F-03; interruption and startup recovery verification | P0 |
| Automatic bank synchronization | Provider API/account connection | NOT IMPLEMENTED | Production uses SMS/import; [startup rail registration](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/app/tunga_app.dart:168) | Intentional initial-scope exclusion; SMS-derived updates are not bank API synchronization | No MVP work |
| Direct lending / credit issuance | Origination, underwriting, disbursement service | NOT IMPLEMENTED | [loan creation is ledger tracking](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:24) | Intentional exclusion; tracking an existing/new loan is not offering credit | No MVP work |
| Custodial wallet | Hold or control customers' funds | NOT IMPLEMENTED | Local ledger and USSD handoff; [UssdRail contract](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/rails/ussd_rail.dart:33) | Intentional exclusion; recorded wallet balance is not custody | No MVP work |
| Direct payment processing | Own authorization/clearing/settlement integration | NOT IMPLEMENTED | Production registers USSD, not the fake API test rail | Provider executes payment; tunga initiates and records evidence | No MVP work |
| International payment integrations | Cross-border provider payment APIs | NOT IMPLEMENTED | RWF-only [UssdRail.check](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/rails/ussd_rail.dart:52) | Multi-currency records and FX do not constitute international payment integration | No MVP work |

## 3. Detailed Feature Findings

### 3.1 Accounts

The connected path is More → Accounts → account form/details → Ledger → SQLCipher. Creation saves descriptive metadata, account type/currency, an optional funding source, and one idempotent opening posting inside a transaction. Archive preserves history and prevents new use. Balances are calculated from entries, with liability sign handling; a credit limit is a separate setting.

Evidence: [creation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:114), [metadata updates](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:181), [archive/restore](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:747), [calculated balances](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:871).

Tests inspected, not executed: [account UI flows](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/accounts/accounts_flow_test.dart:111), [metadata preserves balance](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/account_management_test.dart:89), [account type persistence](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/account_types_test.dart:29), [credit limits](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/accounts/credit_limit_test.dart:1).

**Gap:** F-02. A wallet's editable provider and its payment eligibility are separate stored facts without synchronization on edit. Acceptance requires both provider-change directions to preserve the intended eligibility rule.

### 3.2 Transactions, balances, corrections, and duplicates

The form validates and posts income/payment through Ledger; transfers and corrections have dedicated paths. Entries are written before the transaction seals them. Database constraints enforce balanced per-currency postings, immutable posted amounts, and unique posting identities. Nested savepoints prevent partial inner saves from leaking into a larger transaction.

Evidence: [transaction form save](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/transactions/add_transaction_screen.dart:190), [transfer](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:2053), [refund/reversal](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:2330), [category and metadata editing](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:2517), [posting/savepoints](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:2664).

**Delete/edit distinction:** hard deletion of posted money and in-place amount editing are intentionally prohibited. Descriptive editing, recategorization, and linked financial corrections exist. The literal destructive-delete request is not implemented; adding it would conflict with the approved audit-preserving architecture, so it is not recommended as an MVP fix.

Tests inspected: [transaction flows](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/transactions/transaction_flows_test.dart:116), [ledger constraints](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/ledger_test.dart:139), [atomic failure cases](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/failed_save_test.dart:68), [FX transfers/reversals](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/multi_currency_test.dart:112). Fresh execution remains pending.

### 3.3 Beneficiaries

More → Beneficiaries connects to BeneficiaryBook. The service validates names/destinations, detects collisions, supports multiple destinations, preserves recipient history, and archives/restores. Reusing a beneficiary with several destinations prompts for the destination; removing its last active destination is refused.

Evidence: [add/update](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/beneficiaries/beneficiary_book.dart:157), [destination changes](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/beneficiaries/beneficiary_book.dart:237), [archive/restore](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/beneficiaries/beneficiary_book.dart:351).

Permanent deletion is deliberately absent. Archive is the implemented removal behavior; historical recipient snapshots are preserved. Any later privacy-driven erasure policy requires a separate decision.

Tests inspected: [UI and repeat payments](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/beneficiaries/beneficiaries_flow_test.dart:358), [historical destinations](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/beneficiaries/beneficiary_book_test.dart:381), [multi-destination invariants](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/beneficiaries/beneficiary_destinations_test.dart:170).

### 3.4 USSD payment lifecycle and confirmation

Pay → review → create intent → send attempt → UssdRail → native dialer is connected. Supported provider/currency/destination validation occurs before handoff. The production source profile is MTN MoMo; eKash is a route from that wallet to supported other destinations, not proof of an Airtel source rail.

**Positive state finding:** opening USSD does not produce success. Started/unknown/failed states remain separate. Returning from the rail and recovering an interrupted attempt do not assume payment completed. A user report posts USER_REPORTED evidence; an exactly matched provider text can upgrade evidence without posting twice. A retry after an unknown result requires the person's check.

Evidence: [review confirmation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_review_screen.dart:50), [send](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:238), [return/recovery](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:332), [user report/retry](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:432), [message matching](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:670), [single settlement](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:789).

Tests inspected: [starting never posts](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/payment_orchestrator_test.dart:296), [unknown rail result](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/payment_orchestrator_test.dart:335), [matching and duplicate messages](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/payment_orchestrator_test.dart:933), [posting rollback](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/payment_orchestrator_test.dart:1222), [review dials once without success claim](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/send_money_flow_test.dart:1236).

**Still NOT VERIFIED:** current device/provider menus, denied permissions, missing telephony, interruption, delayed/missing SMS, and real PIN handoff. No real payment is requested for the audit's automated checks.

### 3.5 SMS capture, history, and notices

Direct SMS, notification fallback, exact sender switches, history import, account suggestions, stored message identities, and balance-chain checks are implemented in source. Incoming FT IDs identify distinct equal-amount MoMo receipts; tests explicitly cover wrapped notifications and database restart.

Evidence: [native inbox/receiver](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/main/kotlin/tech/corecrest/tunga/ProviderSms.kt:42), [sender rules](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/main/kotlin/tech/corecrest/tunga/MessageSenders.kt:5), [message keys and claims](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/message_capture.dart:45), [history import](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/sms_history.dart:24), [balance-chain confirmation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/balance_chain.dart:66).

Balance arithmetic and sender labels are consistency evidence, **not cryptographic verification by the bank or a provider API**. Service notices have separate storage and do not post financial movements.

Tests inspected: [FT-ID/restart cases](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/message_capture_test.dart:201), [equal-amount receipts](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/message_capture_test.dart:342), [history import](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/sms_history_test.dart:1), [service notices](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/notifications/service_notices_test.dart:230).

**Gaps:** F-01/F-04. The [SMS tracker](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/docs/TUNGA-SMS-PLAN.md:165) also leaves dual-wallet routing by SIM and some BK card formats unresolved. These are explicit coverage limits, not grounds to invent general bank synchronization.

### 3.6 Planned payments and income

Plans persist schedules, pauses, occurrence choices, and settlement links. They support once/weekly/monthly/yearly repetition, partial settlement, amount changes, skip/cancel/reopen, archive/restore, and recording/linking actual transactions. A plan alone does not change a balance. Planned income is separate and matches incoming rather than outgoing candidates.

Evidence: [plan form](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/plan_form_screen.dart:185), [settlement and allocation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/planned_book.dart:303), [income direction](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/planned_types.dart:17), [candidate type filter](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/planned_book.dart:871).

Tests inspected: [recurrence/boundaries](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/planned/due_dates_test.dart:1), [persistence/settlements](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/planned/planned_book_test.dart:109), [planned income](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/planned/planned_income_test.dart:90), [reminders](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/planned/phone_reminders_test.dart:1).

Phone reminders are native, best effort, and scheduled for Rwanda time. Permission denial, reboot, battery restrictions, and cancellation still require device checks. Plans are **not automatic debit instructions**.

Additional source concern, **not an established ordinary-UI failure:** the low-level settlement method does not enforce direction as strongly as the candidate filter. [PlannedBook.settle/_transactionTotal](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/planned/planned_book.dart:303) and [candidate filtering test](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/planned/planned_income_test.dart:103) warrant a fabricated direct-service regression. No reachable wrong-direction user flow was established, so this is not promoted to a P0 finding.

### 3.7 Loans

Loans are local liabilities, not issued credit. Existing loans post opening debt; newly received loans post balanced asset/liability movements rather than earned income. Repayments record the actual outgoing payment; principal reduces liability through a linked posting. Unknown splits do not silently reduce principal. Estimated interest is labelled and can be replaced by the lender's balance.

Evidence: [loan creation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:24), [installments](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:212), [repayment/linking](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:453), [estimated principal](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:538), [replace split](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger_loans.dart:581).

Ordinary money/FX uses exact integer/rational handling; loan interest estimation uses floating-point annual/day arithmetic and is marked estimated. It would be inaccurate to claim there is no floating point anywhere in tunga.

Tests inspected: [loan accounting and splits](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/loans/loan_ledger_test.dart:50), [installments and MoMo texts](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/loans/loan_installments_test.dart:87), [atomic repayment/settlement](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/failed_save_test.dart:68).

A lender's full amortization schedule entered ahead is explicitly deferred in the [loan tracker](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/docs/TUNGA-LOANS-PLANNED-PAYMENTS-PLAN.md:191). Cross-currency loan repayment is not verified merely because ordinary transfers support FX. F-06 concerns the Insights payoff display, not proof that stored outstanding principal is wrong.

### 3.8 Basic and advanced Insights

Activity and Insights share MoneyFigures classification. Received, Borrowed, Spent, Loan payments, fees, and corrections have explicit treatment. Month boundaries are shared, category breakdowns derive from ledger lines, and unavailable conversions are normally disclosed.

Evidence: [classification](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/money_figures.dart:41), [shared calculations](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/money_figures.dart:127), [report completeness](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/money_figures.dart:314), [loadInsights](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/insights_data.dart:45).

Month/Trends/Progress and 3/6/9/12-month spans exist. Trends calculates actual comparisons, payees, and account fees. Progress reconstructs net worth and shows loans and recurring costs. The current-month outlook is conditional on recorded expected income and obligations, not a statistical prediction or financial-health/advice engine.

Tests inspected: [financial classifications and missing FX](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/insights/money_figures_test.dart:95), [expected-income timing](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/insights/still_due_test.dart:342), [trends/progress](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/insights/trends_progress_test.dart:95).

**Gaps:** F-05/F-06. Historical net worth intentionally falls back to the earliest available rate before historical rates exist ([fallback](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/progress.dart:129)), but the chart does not explain that historical FX approximation clearly. Detected recurring costs are labelled “Looks monthly · not planned”; they must not be described as contractual obligations. This differs from the original Insights plan's narrower recurring-spending proposal.

### 3.9 Multi-currency and reports/export

Accounts keep a fixed currency. Amount parsing uses integer minor units with a significant-digit limit; FX conversion uses BigInt fractions with explicit rounding and stores conversion provenance. Balances remain currency-specific; reporting totals require conversion.

Evidence: [Money/parseAmount](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/currency.dart:25), [exact exchange arithmetic](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/fx/exchange_rate.dart:10), [stored transfer conversion](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:2053), [rate selection](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/fx/rate_book.dart:90).

CSV uses selected accounts/dates, optional opening balances, one tracked posting per row, separate fees, exact decimal text, Unicode BOM, quoted fields, and spreadsheet-formula escaping. Native Android save/share uses a document picker and temporary URI grants. CSV is explicitly unencrypted and is not a restorable backup.

Tests inspected: [FX transfers](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/ledger/multi_currency_test.dart:112), [FX arithmetic](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/fx/exchange_rate_test.dart:1), [CSV integrity and large exports](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/export/transaction_csv_test.dart:81), [native cache bounds](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/test/kotlin/tech/corecrest/tunga/CsvExportFilesTest.kt:1).

PDF/XLSX export and scheduled reports were not established and are not required additions to the current CSV scope.

### 3.10 Backup, startup, privacy, and native integrations

Source controls include SQLCipher fail-closed opening, a securely generated database key, refusal to replace a missing key for an existing database, forward migrations with backups, exact backup-schema checks, device rekeying, and undo restore. Optional app lock wraps the navigator; Android screen privacy uses FLAG_SECURE while lock is enabled. Android automatic cloud backup is disabled.

Evidence: [encrypted open/migrations](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/data/database/app_database.dart:24), [key handling/startup](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/data/database/database_key.dart:19), [backup validation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/backup/backup.dart:57), [app lock](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/security/app_lock.dart:105), [lock gate](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/security/app_lock_gate.dart:43), [manifest](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/main/AndroidManifest.xml:26).

Tests inspected: [database encryption](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/data/app_database_test.dart:27), [older-data upgrade](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/data/upgrade_test.dart:109), [backup rejection/undo](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/backup/backup_test.dart:48), [lock behavior](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/security/app_lock_test.dart:27).

**Gap:** F-03. Interrupted multi-file restore swaps and recovery also need explicit validation. Contact picking, QR capture, merchant location, reminders, background SMS, and process restart have native code; Dart fake-channel tests alone cannot certify Android behavior. Native unit tests currently cover sender rules and CSV cache handling, not all these bridges.

No financial-content logging sink or production analytics/crash-reporting integration was identified in the reviewed application paths; this is not proof about transitive native libraries or all device diagnostics. The fixed FX endpoint and Shorebird use the network; “local-first” must not be interpreted as “the app never connects.”

### 3.11 Outside-scope financial services and monetization

No production bank-login/API synchronization, credit issuance, custody, direct clearing/settlement API, or cross-border payment integration was found. The test fake API rail is not registered in production. Do not conflate SMS bookkeeping, multi-currency records, or a tracked loan with those services.

No premium entitlement, purchase/subscription billing, paywall, or monetization backend was established in the reviewed app/dependency paths. Advanced features existing in the app does not make them commercially gated premium features. Monetization is a business decision and future implementation, not a required blocker for a free private beta.

## 4. Startup Readiness Assessment

| Dimension | Assessment | Evidence / acceptance gate |
|---|---|---|
| MVP completeness | Substantial implementation; acceptance NOT VERIFIED | All main feature groups have connected source paths; F-01/F-02/F-03 and fresh regressions gate external onboarding |
| Payment reliability | PARTIAL | State/evidence model avoids false success on dial; capture retry and provider-consistency findings remain |
| Data integrity | Strong source controls; release acceptance NOT VERIFIED | Balanced/immutable postings, uniqueness and savepoints; validate retries, restore interruptions and upgrade fixture |
| Privacy and security | Source controls present; broader assurance incomplete | Encryption, lock, restricted native surfaces; no runtime/packaged-manifest/security certification |
| Regulatory dependencies | NOT VERIFIED | No legal determination or licensing clearance performed. Reconcile actual initiation/SMS/location behavior, disclosures, provider branding, and distribution with qualified review before public launch |
| Monetization readiness | NOT IMPLEMENTED as paid access | No billing/entitlements found; does not block a deliberately free beta |
| Operational readiness | PARTIAL / external gates NOT VERIFIED | Source release workflow gates tests and signing; dated prior observation showed hosted billing blocks and locally published APK. Current execution/provenance must be checked |
| Launch materials | Drafts present; approval/publication NOT VERIFIED | Store listing, privacy policy, SMS declaration, screenshots and launch media remain untracked draft materials |

### 4.1 Release and update evidence

[CI](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/.github/workflows/ci.yml:1) pins action commits, checks formatting/analyzer/tests, restricts release to a version-matching tag, requires Android signing, and builds through Shorebird with tunga's public patch key. [Patch workflow](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/.github/workflows/shorebird-patch.yml:1) validates exact release/patch inputs, stages before promotion, and requires the private patch key for relevant baselines. Android release builds do not fall back to debug signing.

Source does not prove branch/tag protection, actual key custody, restored-key availability, current billing, a fresh successful build, or which APK is installed on a user's phone. Published artifacts alone are not evidence of tests passing. Native/permission/asset changes require the appropriate APK baseline; compatible Dart changes use the exact baseline's signed patch process.

### 4.2 Documentation and distribution gaps

- [Insights plan](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/docs/insights-plan.md:3) still describes a placeholder and older calculation assumptions despite implemented tabs.
- [Merchant tracker](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/docs/TUNGA-MERCHANT-PLACES-PLAN.md:12) still marks built features as unreleased.
- The generic loan implementation proposal is superseded by [the actual loan tracker](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/docs/TUNGA-LOANS-PLANNED-PAYMENTS-PLAN.md:1); old unchecked proposal boxes must not be treated as proof of missing code.
- [Store listing](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/playstore/store-listing.md:1) and [privacy policy](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/playstore/privacy-policy.md:1) contain placeholders and publication work. The [SMS declaration](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/playstore/sms-declaration.md:1) is a draft, not Play approval. Its blanket transaction-format wording should be reconciled with MoMo service notices, whose full text is deliberately retained.
- The [launch script](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/marketing/launch-video/script.md:1) includes a Play availability call to action and outstanding voice/music publication considerations. Generated media is not proof of a live store listing or cleared rights.
- No new legal obligation is asserted solely from these drafts. Public-release clearance and accurate disclosures remain unverified dependencies.

## 5. Critical Gaps

P0/P1 below are **delivery priorities**, not security severity ratings. All examples are source reasoning, not executed reproductions.

### F-01 — A failed SMS record can still be acknowledged (P0)

**Trace:** [MessageWatcher.check](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/provider_messages.dart:282) reads a batch, calls recording helpers, then acknowledges at line 296. [_receive](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/provider_messages.dart:304) catches recording exceptions; [_receiveNotice](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/provider_messages.dart:315) also suppresses save failures. [ProviderSms.acknowledge](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/main/kotlin/tech/corecrest/tunga/ProviderSms.kt:84) advances the inbox cursor and removes served backlog. Later selection uses a strict timestamp comparison.

**Impact/conditions:** a recognized text fails persistence, no duplicate path has already saved it, and batch acknowledgement succeeds. Routine catch-up can then stop retrying that text. A still-active notification or manual history re-import can recover some cases; neither guarantees recovery. Initial import runs once and is not an established-user retry mechanism. The dedicated notice queue's save-before-ack behavior does not protect the separate SMS batch.

**Gap in tests:** [current inbox tests](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/payments/mtn_messages_test.dart:824) cover success and inbox-read failure, not a recognized-message save failure inside the batch.

**Smallest direction:** propagate per-message persistence outcomes and acknowledge only durable success or an explicit nonretryable disposition; preserve retries without duplicate postings. Validate with fabricated SMS, completed initial import, a temporary failing insert, no active notifications, and a second successful catch-up.

### F-02 — Provider edit and funding eligibility disagree (P0)

**Trace:** [editable provider](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/accounts/account_form_screen.dart:215) → [edit save](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/accounts/account_form_screen.dart:115) → [Ledger.updateAccount](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/ledger/ledger.dart:181) changes institution but not funding_sources. [payment source validation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/payments/payment_orchestrator.dart:960) uses the stored funding provider without comparing the displayed institution.

**Impact/conditions:** an MTN RWF wallet edited to Airtel can retain MTN payment eligibility; the inverse can remain tracking-only. Source establishes inconsistent provider selection, **not an observed wrong charge**.

**Smallest direction:** synchronize eligibility atomically with provider edits, or prohibit unsupported provider changes, and enforce the same rule at final source validation. Reproduce using a disposable database and fake rail preview only; never dial.

### F-03 — Restore is armed before replacement consent (P0)

**Trace:** [BackupScreen._restore](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/backup/backup_screen.dart:174) stages the apply-on-start file before showing the Replace dialog at line 184. Normal Cancel discards it, but an unmounted return and error/finally paths do not reliably disarm it. [startup](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/data/database/database_key.dart:82) calls [applyStagedRestore](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/backup/backup.dart:176) whenever that file exists, without a committed-consent marker.

**Impact/conditions:** stopping the disposable app while replacement confirmation is open can leave a candidate that replaces live data on the next launch without Replace having been tapped. A restart error can also leave misleading “unchanged” messaging. The old database is retained for undo: **irrecoverable deletion is not established**. No external attacker was demonstrated.

**Test evidence:** [restore UI test](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/backup/backup_screen_test.dart:207) explicitly expects the staged file before tapping Replace; normal cancel is tested, interruption is not.

**Smallest direction:** separate validation from an armed/committed restore; startup must consume only a confirmed candidate. Exercise dummy datasets A/B, screen disposal, process interruption, failed restart, normal cancel, undo, and partial file swaps.

### F-04 — BKCardalert cannot use notification-only fallback (P1)

[ProviderMessageListener.messagesIn](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/main/kotlin/tech/corecrest/tunga/ProviderMessageListener.kt:89) requires a transactionPrefixes key. BKCardalert exists only in [transactionPatterns](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/main/kotlin/tech/corecrest/tunga/MessageSenders.kt:29), so the later general recognizer is unreachable for it. Direct SMS uses the broader recognizer and can accept the same card text.

**Scope:** SMS access denied/unavailable, notification access enabled, correct default-SMS package and enabled BKCardalert. Package/sender protections are valid but do not fix the prefixes-only gate.

**Smallest direction:** use a shared supported-transaction-sender decision without weakening package or exact-sender checks. Add listener-path fixtures for every allowed sender. [existing sender test](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/android/app/src/test/kotlin/tech/corecrest/tunga/MessageSendersTest.kt:62) does not exercise this listener gate.

### F-05 — Recurring total can appear complete with missing currencies (P1)

[loadProgress](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/progress.dart:218) skips unconvertible plans; line 268 similarly skips historical payment parts. Progress carries no completeness/missing-currency result, while [the monthly headline](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/insights_tabs.dart:829) sums retained costs.

**Illustration, not executed:** RWF 10,000/month plus USD 10/month, with no USD/RWF rate, can leave a headline of RWF 10,000 a month. The missing cost is not disclosed.

**Smallest direction:** carry missing currencies through Progress and withhold or explicitly qualify partial totals, following [MoneyReport's existing pattern](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/money_figures.dart:347). Test missing/restored rates for both planned and detected recurring costs.

### F-06 — Loan payoff date is a principal-only approximation without that qualification (P1)

[payoff calculation](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/progress.dart:179) divides outstanding principal by the full installment and adds consecutive months. [the UI](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/lib/insights/insights_tabs.dart:883) says “Paid off by … at this pace.” The first due date respects occurrence generation, but the subsequent count does not simulate interest, partial remaining installments, later pauses, or end dates.

**Illustration, not executed:** RWF 300,000 outstanding and RWF 100,000 monthly payments produce three months. If each payment includes interest, three payments need not retire RWF 300,000 of principal. [the existing test](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/test/insights/trends_progress_test.dart:211) covers a no-interest scenario only.

**Smallest direction:** suppress unreliable payoff dates or clearly qualify a supported restricted approximation. Do not build a new forecasting engine merely to close this display defect.

### Five highest-impact gaps for external onboarding

1. Durable SMS retry after persistence failure (F-01).
2. Consistent payment-source eligibility after account edits (F-02).
3. Explicitly committed restore consent and safe interruption recovery (F-03).
4. Truthful completeness and assumptions in financial Insights (F-05/F-06).
5. Fresh isolated regressions and supported-device evidence for payment, native capture, lock, backup, and updates.

F-04 remains an additional P1 fallback gap, especially important if a notification-only distribution is needed.

## 6. Recommended Implementation Priorities

| Priority | Work | Why / dependency |
|---|---|---|
| P0 — before external private beta | Reproduce and close/refute F-01, F-02, F-03 with minimal targeted fixes if confirmed dynamically | Protect capture durability, payment-source correctness, and whole-database replacement consent |
| P0 — before external private beta | Establish a safe isolated regression run and capture current results; validate packaged debug/release identity and fixture upgrade/restore | Existing tests and a released APK are not a fresh acceptance record |
| P0 — before external private beta | Run the native permission/lifecycle matrix on a disposable install; scope beta to supported source/provider/SIM configurations | Source/fake-channel evidence cannot establish device behavior |
| P1 — public MVP | Correct or constrain F-04, F-05, F-06; disclose historical FX approximations | Avoid silent fallback loss and misleading financial figures |
| P1 — public MVP | Finalize accurate privacy/store/SMS declarations, support contact, review evidence, distribution/branding review and reproducible release provenance | Drafts and historic tracker ticks do not establish launch approval |
| P1 — public MVP | Reconcile trackers with code and record actual device results and release evidence | Prevent stale plans becoming false completion claims |
| P2 — post-MVP | Dual-SIM/wallet routing, additional card formats, realistic large-data performance, representative cross-currency loan cases | Expand supported coverage only after core invariants are proven |
| P2 — post-MVP | Full lender schedules, deeper debt analysis, optional paid entitlements or advisory features if deliberately chosen | Not required to repair current core paths; no duplication of existing planning/Insights |
| P3 — future expansion | Provider API synchronization, direct processing, lending, custody, international integrations | Outside initial scope; require a separate product, privacy, security, and appropriate legal/partner assessment |

## 7. Recommended Next Steps

### 7.1 Dependency-aware acceptance checklist

- [ ] Preserve the reviewed revision and a disposable fixture copy; do not use the user's financial database or production-installed app.
- [ ] Prepare cached toolchains/dependencies inside an OS-enforced isolated environment; prohibit dependency fetches and live financial traffic.
- [ ] Add/execute focused dummy-data reproductions for F-01/F-02/F-03 before changing implementation; record actual outcomes.
- [ ] Make only the smallest necessary corrections if those reproductions confirm the source findings; this audit itself makes none.
- [ ] Re-run focused regressions, then the full Dart/widget suite, analyzer, formatting check, and cached native unit suite. Record command, revision, environment and actual pass/fail counts.
- [ ] Validate migration from representative older data, encrypted backup to another device key, invalid/newer/foreign backups, confirm/cancel, interruption and undo.
- [ ] Check supported payment-source preview/parameters with fake rails; exercise unsupported/denied/missing-dialer paths without real payment initiation.
- [ ] On a disposable Android install, check SMS and notification-only capture, all supported sender IDs, background/reboot/revocation, reminders, lock, QR/contact/location bridges, and update restart.
- [ ] Correct or constrain F-04/F-05/F-06; add missing-FX, interest/partial-installment and fallback fixtures.
- [ ] Confirm the actual release-signing identity, native permission/component manifest, exact Shorebird baseline/key policy, and a reviewable build/test record before distributing a new APK or patch.
- [ ] Finalize launch documents and confirm external publication/approval rather than inferring it from local drafts.
- [ ] Reassess private-beta readiness against recorded results. Approve only an explicitly supported configuration; keep unresolved configurations out of the beta claim.

### 7.2 Safe validation commands — plan, not executed results

Only run these in the prepared disposable environment with cached dependencies and enforced isolation:

    dart format --output=none --set-exit-if-changed lib test integration_test
    flutter analyze --no-pub
    flutter test --no-pub --reporter expanded
    android/gradlew.bat -p android --offline --no-daemon :app:testDebugUnitTest

Device integration testing is restricted to a disposable emulator/test installation. The [README warning](C:/Users/rugce/OneDrive/Documents/ChatGPT/tunga/README.md:69) explains that Flutter device tests can uninstall the production package and erase its data. Never run that test command against an installation the user needs to keep.

**Result for every command above in this audit: NOT RUN.** No historic pass count is reused as a current result.

### 7.3 Manual evidence still required

| Area | Evidence to record |
|---|---|
| Payment initiation | Correct supported provider/menu/parameters; denied permission; no telephony; interruption; unknown outcome; no success merely from opening USSD |
| Capture | Each chosen sender, direct SMS versus notification fallback, repeated/equal-amount messages, failed-save retry, closed app, restart, permission revocation |
| Plans and loans | Month-end/leap-year boundaries, partial/overdue/changed amount, linked/reversed transactions, estimated versus lender-confirmed splits, no duplicated obligations |
| Privacy | Device-lock fallback, relock timing, screenshot/Recents protection, hidden amounts/semantics, notification content choices |
| Recovery | Validate versus confirm, process stop while confirmation is open, failed restart, file-swap interruption, prior-data undo |
| Export | Actual Android save/cancel/share behavior and a parsed dummy CSV with exact amounts, escaping, fees and both transfer currencies |
| Updates and operations | Exact baseline, signature/key policy, staged patch then tested promotion, restart/data retention, actual installed version and reproducible release evidence |

This report describes what the current source and inspected tests establish, what they do not establish, and the minimum follow-up evidence needed. It does not authorize implementing fixes or publishing a release.

