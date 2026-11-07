# RANGA
## Product Requirements Document (PRD)

| Field | Value |
|---|---|
| Version | 1.0 |
| Date | 4 November 2026 |
| Status | Proposed requirements baseline |
| Product | Ranga (new standalone product; Menya/Montra is a reference only) |
| Primary market | Rwanda |
| Primary platform | Flutter / Android-first |
| Secondary platform | Web |
| Product direction | Payments-first personal finance platform |

> **Document status:** Ranga is the working brand name, pending trademark and market-confusion clearance. This PRD describes intended capabilities; nothing is implemented until it exists in the Ranga repository and passes its acceptance tests.

---

## 1. Executive Summary

### 1.1 Product Overview

Ranga is a mobile-first financial application that enables users to initiate payments, manage their financial accounts, track transactions, understand their spending, and make better financial decisions from a unified interface.

Unlike conventional personal finance management applications, Ranga adopts a **payments-first approach**. Users should be able to open Ranga, select a recipient, specify an amount, choose a supported funding source, and initiate a payment with minimal friction.

At the same time, the application provides visibility into accounts, income, expenses, liabilities, upcoming payments, savings, and financial health.

Ranga will initially rely on existing supported payment initiation mechanisms, including mobile money USSD integration. Future integrations may enable direct payment initiation through licensed payment service providers, banks, and other authorized financial infrastructure.

### 1.2 Product Vision

**Make moving and managing money one seamless experience.**

Ranga aims to become a financial companion that bridges the gap between the applications people use to transact and the tools they use to understand their finances.

### 1.3 Value Proposition

Ranga combines three capabilities:

1. **Move money:** Initiate supported payments easily, reuse recipients, and follow transaction progress.
2. **Manage money:** Track accounts, transactions, loans, recurring payments, budgets, and savings.
3. **Understand money:** Obtain useful insights into spending patterns, financial commitments, and overall financial health.

The first capability drives everyday engagement. The second and third encourage continued use.

### 1.4 Product Principles

- Payments first, without sacrificing financial management.
- Mobile-first, optimized for one-handed operation.
- Local-first, with privacy as a foundational property.
- Minimal interfaces that emphasize useful actions.
- Consistent interaction patterns across features.
- Transparent financial information with explicit data provenance.
- Financial integrity: never assume a payment succeeded because initiation was attempted.
- Expand payment infrastructure without redesigning the entire application.

---

## 2. Problem Statement

### 2.1 Existing User Problems

People frequently use separate applications to:

- Send money through mobile money wallets.
- Initiate transfers from banking channels.
- Pay utilities, merchants, and service providers.
- Track personal expenses and income.
- Monitor account balances and liabilities.
- Manage recurring payments and upcoming commitments.

This creates a fragmented experience. Users may know how much they have in individual accounts but struggle to understand their complete financial position. They may also initiate payments frequently to the same recipients while repeatedly entering recipient details.

Financial management applications often solve the visibility problem but do not provide useful payment functionality. Payment applications, meanwhile, often focus on transactions without providing a comprehensive view of financial health.

### 2.2 Ranga's Opportunity

Ranga will address this fragmentation by combining transaction initiation with personal financial management. The application should make common payments easy while helping users maintain a complete and understandable financial record.

### 2.3 Product Constraints

Ranga must distinguish between:

- Payments initiated through an external provider.
- Payments independently confirmed by a provider.
- Payments manually confirmed by the user.
- Financial transactions recorded for tracking purposes.
- Bank balances independently verified through authorized integrations.
- Estimated or user-maintained balances.

These distinctions must be reflected in the interface, data model, and reporting logic.

---

## 3. Target Audience

### 3.1 Primary Users

**Mobile money users:** Individuals who regularly send or receive money through mobile money services and want a simpler initiation experience.

**Multi-account users:** Individuals who maintain several financial accounts, including bank accounts, mobile wallets, cash accounts, and savings accounts.

**Financially conscious users:** Individuals seeking visibility into expenses, liabilities, recurring payments, and financial progress.

### 3.2 Secondary Users

**Households and families:** Users who want to share selected financial information with a partner or family member, subject to explicit permissions.

**Small business operators and freelancers:** Individuals who need to initiate common payments and understand their personal or business-related cash flows. Business-specific features are outside the initial release scope.

### 3.3 Primary Jobs to Be Done

- When I need to pay someone, I want to initiate the payment quickly.
- When I pay someone regularly, I want to find them without typing everything again.
- When I have several accounts, I want to choose the appropriate payment source.
- When I initiate a payment, I want to know whether it actually completed.
- When I spend money, I want my financial records to remain accurate.
- When I open the application, I want an immediate view of my most relevant financial information.
- When a payment is approaching, I want to know before it becomes overdue.

---

## 4. Product Scope and Release Strategy

### 4.1 Relationship to Menya

**Ranga is a separate codebase.** Menya/Montra is a working example to learn from, not a foundation to build on. Ranga shares no packages, dependencies, or copied source with it, uses its own application ID and database, and is not constrained by Menya's architecture, schema, or feature set.

Menya has explored the following areas, which makes it useful as a reference for behavior and edge cases:

- Flutter mobile application.
- Local-first financial storage.
- Accounts and balance tracking.
- Manual transaction management.
- Income and expense categorization.
- Financial insights.
- Recurring financial commitments.
- Loan and liability tracking.
- Mobile money USSD payment initiation.
- Recipient reuse and suggestions.
- Web application and synchronization architecture.

**Important:** Lessons from Menya, including USSD menu sequences, must be re-verified for Ranga rather than assumed. A Menya feature enters Ranga only through this PRD and the MVP plan, not because it already exists there.

### 4.2 Release Classification

| Release | Focus |
|---|---|
| R1 — Payments-first foundation | New app foundation, Home, Pay, USSD initiation, payment lifecycle, accounts, activity |
| R2 — Financial intelligence | Insights, recurring payment improvements, better categorization, reconciliation |
| R3 — Expanded payments | Additional payment rails, QR payments, bills, authorized provider integrations |
| R4 — Connected finance | Authorized account data access, financial consolidation, richer automation |
| R5 — Shared finance | Household financial views, permissions, collaboration |

Future releases are conceptual and subject to commercial, technical, and regulatory readiness.

### 4.3 Initial Release Boundaries

The first release will not:

- Operate as an independent bank.
- Custody customer funds.
- Issue its own electronic money.
- Store customer bank passwords.
- Claim live bank connectivity without an authorized integration.
- Claim successful payment settlement based solely on launching USSD.
- Offer unsupported payment methods as fully operational features.

> **MVP clarification:** The companion `RANGA-MVP-IMPLEMENTATION-PLAN.md` narrows R1 to account CRUD, manual transactions, full ledger, beneficiary CRUD, and supported USSD initiation. Insights are explicitly post-MVP.

---

## 5. Navigation Architecture

### 5.1 Primary Navigation

The long-term mobile application shall provide five primary navigation destinations:

| Destination | Purpose |
|---|---|
| Home | Payment shortcuts, accounts, upcoming commitments |
| Pay | Universal payment initiation |
| Insights | Spending, income, savings, financial analytics |
| Activities | Payment attempts, completed transactions, financial history |
| More | Accounts, budgets, goals, loans, settings, other features |

The **More** tab shall use an upward-pointing arrow icon, consistent with the approved design direction. Navigation icons shall always have visible labels.

**MVP navigation:** Insights will be implemented after MVP. Until then, its tab says plainly that it's coming, rather than acting as a misleading dashboard. The app opens on Home.

### 5.2 Navigation Behavior

- Home opens the payments-first dashboard.
- Pay opens the payment composer.
- Insights opens the analytics overview when implemented.
- Activities opens the unified activity list.
- More opens the secondary feature directory.
- Navigation shall preserve sensible state when switching tabs.
- Sensitive payment drafts shall not be silently submitted; potentially destructive navigation shall prompt where appropriate.

---

## 6. Home Screen Requirements

### 6.1 Objective

The Home screen shall enable users to initiate payments immediately while retaining quick access to financial information. It shall not resemble a conventional analytics-heavy dashboard.

### 6.2 Required Sections

**Header:** Ranga logo or wordmark, notification icon, and profile shortcut. No greeting, tagline, or oversized promotional banner.

**Primary payment action:** A prominent **Send Money** button near the top, opening the payment composer.

**Quick actions:** Scan QR, Pay bills, Buy airtime, Request money. Each must have a clear enabled, unavailable, or upcoming state based on integration support. Unsupported actions are not to be presented as operational.

**Accounts:** Compact overview, potentially using the approved stacked-card presentation with one foreground card and additional cards visually indicated behind it.

**Net worth:** Total assets minus liabilities from recorded financial information, differentiated from live provider-verified values. This arithmetic summary can exist before the Insights module.

**Coming up:** Next important payment or commitment; prioritize overdue or imminent items.

**Recent recipients:** Accessible shortcuts where useful without overloading the first viewport.

### 6.3 Functional Requirements

| ID | Requirement | Priority |
|---|---|---|
| HOME-001 | Send Money shall be immediately visible | P0 |
| HOME-002 | Home shall display supported quick actions | P0 |
| HOME-003 | Users shall access account details from account cards | P0 |
| HOME-004 | Home shall display a compact financial overview | P0 |
| HOME-005 | Home shall display the next relevant financial commitment | P1 |
| HOME-006 | Users shall access recent recipients with minimal interaction | P1 |
| HOME-007 | Users shall hide sensitive balances | P1 |
| HOME-008 | Sections shall display meaningful empty states | P0 |
| HOME-009 | Home shall work without internet for locally available content | P0 |

### 6.4 Acceptance Criteria

- Primary payment action is accessible without scrolling on supported compact devices.
- User can begin a payment with one tap.
- Content does not overlap the Android navigation bar.
- Hidden balances remain hidden until explicitly revealed.
- Account figures are not falsely labeled provider-verified.
- Unsupported payment actions cannot initiate a payment.
- Rebuilding the screen does not repeatedly execute unnecessary database queries.

---

## 7. Universal Payment Experience

### 7.1 Objective

Create one consistent payment initiation experience capable of supporting multiple payment methods over time.

### 7.2 Payment Flow

1. Select recipient.
2. Enter amount.
3. Select funding account or payment source.
4. Review payment.
5. Confirm initiation.
6. Handoff to authorized payment provider.
7. Display actual payment status or request confirmation where verification is not possible.

Recipient, amount, and source may be completed in different orders. Valid information must persist when earlier selections change.

### 7.3 Pay Screen Layout

**Header:** Back button, Pay title, and optional QR shortcut where supported.

**Recipient selector:** Selected recipient name and destination (such as a phone number), change option, search by supported identifiers, recent recipients, and validation where available.

**Amount entry:** Prominent horizontally centered amount with currency indicator, automatic numerical formatting, clear editing state, and no unnecessary colored amount card.

**Suggested amounts (RWF):** 5,000; 10,000; 25,000; 50,000. Configurable; must not overwrite manual entry without a user action.

**Funding source selector:** Selected account or wallet, provider/type, balance when known and labeled by provenance (such as "Tracked balance"; "Available" only when provider-verified), selection control, and ineligible-source handling.

**Custom numeric keypad:** Remains on-screen throughout amount-entry stage.

**Continue:** Goes to payment review only when required inputs are valid.

### 7.4 Functional Requirements

| ID | Requirement | Priority |
|---|---|---|
| PAY-001 | Select or enter recipient | P0 |
| PAY-002 | Enter amount with custom keypad | P0 |
| PAY-003 | Amount is centered and legible | P0 |
| PAY-004 | Suggested amounts update amount immediately | P0 |
| PAY-005 | Select eligible funding source | P0 |
| PAY-006 | Validate funding source compatibility | P0 |
| PAY-007 | Review payment details before initiation | P0 |
| PAY-008 | Initiate supported MoMo USSD payments | P0 |
| PAY-009 | Record attempts separately from completed transactions | P0 |
| PAY-010 | Guard against duplicate initiation | P0 |
| PAY-011 | Display reliably known fees | P1 |
| PAY-012 | Repeat eligible historical payments | P1 |
| PAY-013 | Save and manage recipients | P1 (P0 in MVP plan) |
| PAY-014 | New providers integrate via reusable adapters | P1 |

### 7.5 Amount Validation

- Reject zero and negative amounts.
- Enforce provider minimum/maximum limits when known.
- Check funding-source eligibility.
- Handle amounts exceeding known funds, while distinguishing tracked balances from verified balances.
- Preserve integer RWF accurately.
- Format thousands separators without modifying the underlying value.
- Support different currency precision rules later.
- Support backspace, clear, and appropriate pasted/hardware input.
- Avoid floating-point representation for money.

### 7.6 Custom Keypad

- Anchored within Pay amount-entry interface.
- Accessible, sufficiently large targets.
- Digits 0–9 and backspace. A forward key moves from the number to the amount, then continues, as **Continue** does.
- Visual and accessibility feedback.
- Supports font scaling and compact screens without clipping.
- Supports hardware keyboard input where available.
- Initial RWF implementation does not require fractional digits.
- Continue cannot bypass required review and initiation confirmation.

### 7.7 Funding Sources

Sources may represent mobile wallets, bank accounts, and future payment instruments. **A tracked account is not automatically an eligible funding source.** Only sources connected to supported, authorized initiation methods may be used. If none is eligible, explain why and offer an appropriate next step.

---

## 8. Payment Lifecycle and Financial Integrity

### 8.1 Core Principle

**Initiated does not mean paid.** Distinguish preparation, handoff, processing, confirmation, and financial recording.

### 8.2 Payment Status Model

| Status | Meaning |
|---|---|
| Draft | Payment details being prepared |
| Ready | Required details valid |
| Initiation requested | User explicitly initiated payment |
| Handoff started | External payment flow launched |
| Awaiting confirmation | Final outcome not established |
| Completed | Authoritative source confirmed completion |
| Confirmed by message | A provider SMS or notification matching the attempt was received; not a direct provider confirmation |
| User-reported completed | User reports completion; not independently verified |
| Failed | Reliable evidence indicates failure |
| Cancelled | Cancellation confirmed or explicitly recorded |
| Expired | Authorization/confirmation window expired |
| Reversed | Previously completed payment subsequently reversed |

A payment may remain unresolved indefinitely when trustworthy confirmation is unavailable.

**Posting rule:** A payment reaches the ledger once, through either **a matched provider message** (*Confirmed by message*) or **the user reporting that it completed** (*User-reported completed*). Each posted record keeps its label. Failed, cancelled, expired, and unresolved attempts never post.

### 8.3 USSD Handling

1. Prepare supported USSD request.
2. Display and review details.
3. Require explicit user initiation.
4. Launch external USSD flow.
5. Record the handoff attempt.
6. On return, default to awaiting confirmation unless authoritative status information is available.
7. Permit user-reported outcome, visibly distinguished from message and provider confirmation.
8. Post according to the posting rule in 8.2. A message arriving after a user report adds evidence to the existing record and never posts a second time.

Do not infer success because the app resumes or the USSD interface closes.

### 8.4 Ledger Handling

Ranga uses a **double-entry ledger**: every posted transaction writes entries that sum to zero per currency, and an account's balance is the sum of its entries. The other side of a payment is an internal income or expense account for its category. Users don't see these as accounts, and one transaction appears as one line in Activities. Beneficiaries, merchant codes, and other people's accounts are not ledger accounts; they stay as details on the transaction. Distinguish confirmed, message-confirmed, user-recorded, pending, cancelled/failed, reversed, and internal transfer records. Unconfirmed attempts do not automatically decrease balances. Transfers between owned accounts are not spending/income. Reversals are linked financial movements, not deletion or silent mutation of original records.

### 8.5 Duplicate Prevention

Use unique attempt identifiers and idempotent posting operations. Repeated taps, app restarts, manual entries, imports, and provider callbacks must not double-count a single financial event.

---

## 9. Accounts and Financial Management

### 9.1 Account Types

Bank accounts, mobile money wallets, cash, savings accounts, credit cards, loans, and user-defined accounts.

### 9.2 Data Sources

Each account balance shall have identifiable provenance: user-maintained, derived from transactions, imported from statements/files, or provider-verified through authorized integration.

### 9.3 Requirements

| ID | Requirement | Priority |
|---|---|---|
| ACC-001 | Add, edit, archive, view accounts | P0 |
| ACC-002 | Track balances and transactions | P0 |
| ACC-003 | Support multiple account types | P0 |
| ACC-004 | Distinguish assets and liabilities | P0 |
| ACC-005 | Calculate net worth | P0 |
| ACC-006 | Transfers between owned tracked accounts | P1 (P0 in MVP plan) |
| ACC-007 | Reconcile manual and imported records | P1 |
| ACC-008 | Record balance provenance | P0 |
| ACC-009 | Live balance integrations | Future |

### 9.4 Financial Features

Income and expenses, categories, recurring commitments, upcoming payments, loans and credit, budgets, goals, spending summaries, and financial position. Financial tracking remains available even if a user never initiates payments.

---

## 10. Insights

> **Release:** Post-MVP. The MVP may display simple ledger-derived account balances/net worth, but shall not build an Insights dashboard.

### 10.1 Objective

Provide actionable financial understanding without overwhelming the user.

### 10.2 Required Insights

- Monthly income and expenses.
- Net cash flow.
- Spending by category.
- Month-over-month spending comparison.
- Savings rate.
- Net-worth trend.
- Upcoming obligations.
- Budget utilization.
- Unusual spending changes.

### 10.3 Quality

Use eligible posted transactions only; avoid double-counted transfers; exclude unconfirmed attempts; account for reversals; indicate incomplete datasets and avoid presenting estimates as verified.

### 10.4 Acceptance Criteria

- Accessible via main navigation when released.
- Reconciles with underlying ledger.
- Explains empty/incomplete datasets.
- Works with locally stored data offline.

---

## 11. Activities

### 11.1 Objective

A unified searchable history of financial events.

### 11.2 Activity Types

Payment attempts, confirmed payments, manual expenses, income, transfers, reversals, recurring commitments, and account adjustments.

### 11.3 Required Capabilities

- Chronological feed.
- Filter by account, type, status, date.
- Search by description or recipient.
- Detailed records, including provenance.
- Correct or categorize eligible entries.
- Distinguish payment attempts from posted financial transactions even when visually grouped.

---

## 12. More Section

### 12.1 Objective

Access secondary features without crowding primary navigation.

### 12.2 Directory

Accounts, budgets, goals, loans, recurring payments, categories, recipients, shared finance (when available), data import/export, notifications, security, privacy, settings, and help/support.

### 12.3 Interaction

Use upward arrow icon. Choose a clear, accessible dedicated directory or expandable panel after testing; maintain predictable navigation.

---

## 13. Design and User Experience

### 13.1 Approved Direction

**Flat Material-inspired, light-first, solid surfaces:** one soft white for the canvas and surfaces, no shadows, rounded corners and barely visible borders, deep evergreen, restrained lighter green, dark ink text, minimal borders, clear typography, no excessive decoration.

### 13.2 Avoid

- Purple/violet branding.
- Fluorescent orange.
- Unnecessary gradients.
- Glassmorphism, translucent/glossy surfaces.
- Decorative flowing backgrounds.
- Oversized marketing messages in transactional screens.
- Competing primary actions and dense dashboards that hide payments.

### 13.3 Proposed Tokens

| Token | Value |
|---|---|
| Primary evergreen | `#006747` |
| Dark evergreen | `#073D2C` |
| Main background | `#FAF9F6` |
| Surface | `#FAF9F6` |
| Main text | `#14241D` |
| Secondary text | `#66736B` |
| Positive | `#137B51` |
| Logo accent | `#94F5A0`; used only in the logo, not the interface |
| Warning | Accessible amber/brown pair; validate |
| Error | Accessible muted red pair; validate |
| Base spacing | 8dp |
| Fine spacing | 4dp |
| Minimum touch target | 48 × 48dp |
| Standard card radius | 16dp |
| Icon and small shape radius | 12dp |

The colors, steps and corners are fixed `RangaColors` and `RangaSpacing` tokens. Sizes that follow the window are in §13.5.

### 13.4 Typography

Legible modern sans serif; large hierarchical monetary amounts; tabular figures for aligned numbers; clear secondary labels; font scaling; avoid truncating critical numbers.

Material's 2021 type scale at full size: 16sp body text (`bodyLarge`), 14sp secondary text and labels (`bodyMedium`, `labelLarge`), 12sp captions and bar labels. Main buttons use 16sp. Only page titles, section headings and the amount on Pay follow the window (§13.5). Android's text size setting scales all of it, and is never turned off; a part that can't grow without breaking, such as a number pad digit, caps it at 1.5×.

### 13.5 Responsive Behavior

Sizes come from the window's logical size, never its resolution or density, as one of three `RangaSizes` sets carried by the theme. `RangaAdaptiveTheme` picks the set above the navigator, and only rebuilds when the window changes enough to change it. Widgets read it with `context.sizes`, never working a size out themselves.

| Token | Compact | Standard | Spacious |
|---|---|---|---|
| Window | under 360 wide or 640 tall | otherwise | 412+ wide and 800+ tall |
| Screen padding (`screen`) | 16dp | 16dp | 20dp |
| Between sections (`section`) | 16dp | 20dp | 24dp |
| Inside a card (`card`) | 12dp | 16dp | 16dp |
| Between fields and rows (`gap`) | 8dp | 12dp | 12dp |
| Inside a list row (`tile`) | 12dp | 12dp | 14dp |
| Row icon or logo (`iconBox`) | 40dp | 44dp | 44dp |
| Main button (`button`) | 52dp | 56dp | 60dp |
| Choices and pills (`control`) | 48dp | 48dp | 52dp |
| Number pad key, tallest (`keypadKey`) | 52dp | 56dp | 64dp |
| Amount on Pay (`amount`) | 36sp | 40sp | 44sp |
| Section heading (`sectionTitle`) | 18sp | 20sp | 20sp |
| Page title (`pageTitle`) | 24sp | 26sp | 28sp |
| Bottom bar (`nav`) | 60dp | 64dp | 68dp |

Parts holding text grow with it rather than clipping: an account card's height comes from its text styles, and number pad keys and pills set a minimum height, not a fixed one.

**Pay** has two parts. The form (payment type, provider, account, recipient, amount, suggestions, category) scrolls and takes the space that's left. The number pad and Continue stay anchored above the bottom bar. Each key is 6.8% of the window's height, between 48dp and the set's `keypadKey`, so a short phone keeps room for the form and a key is always easy to tap. What's typed lives in notifiers: a key only rebuilds the recipient, the amount and the suggestions, and categories are read when the screen loads, never while building.

Validated by widget tests at 320×568, 360×640, 360×780, 393×852, 412×915 and 480×1000, at 1×, 1.3× and 1.5× text, in light and dark. Still to check on devices: gesture and three-button navigation, and Android's display size setting.

### 13.6 Accessibility

48dp minimum targets, suitable contrast, screen-reader labels, logical focus, clear error messages, no color-only meaning, accessible numeric keypad, and keyboard/assistive navigation.

### 13.7 Motion and Performance

Animation communicates meaning, not decoration. Own it at the smallest appropriate widget level, avoiding whole-page rebuilds or repeated synchronous database queries. Respect reduced motion.

### 13.8 Mockup

[Home and Pay mockup](./Ranga%20Fintech%20App%20UI%20Mockup.png). It sets the visual direction and layout for these two screens. Where it differs from this PRD, the MVP follows these adjustments:

| Mockup shows | MVP builds |
|---|---|
| Payment from a BK bank account | An eligible mobile money wallet as the source |
| "Available" balance on a tracked account | A provenance label such as "Tracked balance" |
| Recipient name only | Recipient name and destination |
| Scan QR, Pay bills, Airtime, and Add transaction as active | Pay, Airtime, and Add transaction are active. Scan QR is greyed out until it works |
| Net-worth bars and monthly change | Net worth with assets and liabilities; trends arrive with Insights |
| Home as the payments-first dashboard | The app opens on Home. Accounts are on Home and in More. |
| Gradients on the net-worth card | Solid colors |
| Photos of recipients | Initials |
| "/// Ranga" in the Home header | The lowercase wordmark from `assets/brand/` |
| Bell and profile icons | The bell looks unavailable, with no unread dot, until notifications exist. Profile opens More |
| A loan as the upcoming payment | A manual planned payment; loans are not in MVP |

Also required on Home, though not shown: hide-balances control (HOME-007) and recent recipients (HOME-006). The amount chips must be validated at 360dp and with increased font sizes. Third-party logos such as BK's need permission before launch.

**Accounts screen:** It follows the same visual direction: only the screen name at the top, a Total balance card, "Your accounts" with the first account as a stacked evergreen card, other accounts as rows, and Liabilities listed separately. Total balance counts money held and leaves out money owed. Trend bars wait for Insights, and institution logos need permission.

**Not yet designed:** payment review, awaiting-confirmation and outcome states, and Activities.

---

## 14. Data Architecture and Privacy

### 14.1 Local-First

Core personal finance works with device-local structured storage without persistent internet. Sync, if supported, is optional for ordinary viewing and editing.

### 14.2 Synchronization

Define ownership, authentication, authorization, conflict resolution, deduplication, deletion propagation, restoration, encryption and key management. Sensitive information must not be uploaded without a lawful basis and transparent disclosures.

### 14.3 Core Entities

The proposed schema is in [RANGA-DATA-MODEL.md](./RANGA-DATA-MODEL.md).

| Entity | Purpose |
|---|---|
| UserProfile | Local preferences and user identity |
| Account | Tracked financial account |
| FundingSource | Account eligible for supported payments |
| Recipient | Saved destination |
| PaymentIntent | Intended payment details |
| PaymentAttempt | Individual initiation attempt |
| PaymentStatusEvent | Status changes and evidence |
| Transaction | Recorded financial movement |
| LedgerPosting | One entry of a transaction against a tracked or internal account |
| Category | Transaction classification, backed by an internal income or expense account |
| Budget | Spending allocation |
| Goal | Savings objective |
| RecurringItem | Expected commitment |
| Loan | Liability |
| Household | Shared finance group |
| HouseholdMembership | Permissions |
| SyncState | Synchronization bookkeeping |

### 14.4 Data Integrity

Exact integer/decimal monetary representations; traceable movement; payment intents separate from ledger transactions; reversals preserve history; deduplication; deliberate destructive actions.

---

## 15. Authentication and Security

### 15.1 Application Security

Authentication where necessary; optional biometrics; secure secrets; encryption of sensitive local data; privacy-safe logs; secure networking; session management; recovery; explicitly requested permissions.

### 15.2 Payment Security

Explicit initiation; review destination, source, amount, fees; no sensitive payment data in analytics logs; approved provider authorization; no unauthorized credential storage; supported confirmation claims; safe error disclosure.

### 15.3 Threat Scenarios

Stolen devices, unauthorized local access, recipient substitution, duplicate attempts, fabricated status, leaks via logs/backups, compromised integrations, unauthorized household sharing, and sync replay/conflicts.

---

## 16. Notifications and Reminders

Potential notifications: upcoming/overdue payments, budget alerts, trustworthy payment-status updates, account reminders, and security events.

Configurable, limited lock-screen exposure, no unverified success claims, reliable local scheduling where supported, duplicate prevention.

---

## 17. Family and Shared Finances

> **Post-MVP.**

Household creation, invitations, selected-data sharing, view/edit roles, household overview, revoke/leave/dissolve flows, and appropriate retention. No family member automatically gains access to all accounts and transactions; sharing is explicit and revocable subject to retention obligations.

---

## 18. Technical Architecture Principles

### 18.1 Flutter Mobile

Separation of presentation/domain/data; reusable components; repositories; provider-independent payment abstractions; ledger services; testable state management; appropriate background sync. No direct database queries in widget builds.

### 18.2 Payment Adapters

Provider capability contract for supported payment types, eligible sources, recipient validation, limits, fee estimation, initiation, status retrieval when available, and error mapping. Each adapter declares capabilities rather than pretending universal support.

### 18.3 Web

Complementary experience with consistent domain concepts. USSD handoff and custom mobile keypad need not appear on web; platform-specific behavior is not automatically feature drift.

---

## 19. Non-Functional Requirements

| ID | Requirement | Proposed acceptance target |
|---|---|---|
| NFR-001 | Startup | Measure/optimize cold start on representative Android devices |
| NFR-002 | Payment composer | Target under 1 second for typical local opening |
| NFR-003 | Numeric input | Immediate feedback without perceptible frame drops |
| NFR-004 | Offline | Core local finance works offline |
| NFR-005 | Reliability | Aim for ≥99.5% crash-free sessions |
| NFR-006 | Integrity | No unintended duplicate posting |
| NFR-007 | Accessibility | WCAG-AA-aligned contrasts/interactions |
| NFR-008 | Responsiveness | Compact and large phones |
| NFR-009 | Data protection | Encryption, controls, retention |
| NFR-010 | Battery | No unnecessary background activity |
| NFR-011 | Maintainability | Modular integrations and testable domain logic |
| NFR-012 | Observability | Privacy-safe diagnostic signals |

These are targets pending device baselines, not already achieved results.

---

## 20. Success Metrics

### 20.1 Primary Metric

**Weekly active payment initiators:** Unique users explicitly initiating at least one supported payment in seven days. Initiation is not settlement.

### 20.2 Supporting Metrics

| Metric | Definition |
|---|---|
| Payment initiation conversion | Eligible composers leading to explicit initiation |
| Time to initiate | Composer open to provider handoff |
| Repeat payment use | Attempts using recent/saved recipients |
| Confirmation coverage | Attempts with independently verifiable final outcome |
| Payment error rate | Application/integration errors per attempt |
| Financial engagement | Active account/transaction tracking |
| Insights engagement | Use of post-MVP insights |
| Retention | Return rate over specified window |
| Crash-free sessions | Sessions without crashes |

Targets to be determined from actual baseline instrumentation. Collect minimal data, excluding recipients, account numbers, and amounts unless legally and operationally justified.

---

## 21. Regulatory and Compliance Dependencies

### 21.1 Rwanda Payments

Before enabling direct payment rails, assess whether Ranga acts as a technical interface, technology partner to a licensed institution, agent, or regulated provider. **No licensing exemption is assumed.**

### 21.2 Data Protection

Review Rwanda privacy requirements: controller/processor obligations, lawful basis, transparency, consent where applicable, storage, cross-border transfers, retention and deletion, processor contracts, technical controls.

### 21.3 Distribution

Verify Google Play financial-services declarations, sensitive permissions, and distribution policies.

### 21.4 Brand

Ranga remains a working name until trademark, domain, app-store, and market-confusion assessments are complete.

### 21.5 Gate

No regulated payment capability reaches production without documented legal, partner, security, and regulatory prerequisites.

---

## 22. Product Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Existing Ranga or similar brand | High | Clearance before public launch |
| USSD lacks reliable outcome | High | Unverified status and reconciliation |
| Unsupported bank-account payments | High | Source gating |
| Inaccurate balances | High | Provenance and ledger rules |
| Duplicate payments/ledger entries | High | Attempt identifiers and idempotence |
| Privacy violations | High | Privacy-by-design review |
| Flutter performance degradation | Med–High | Isolated rebuilds; measured queries |
| Too much Home information | Medium | Progressive disclosure |
| Keypad accessibility failures | Medium | Assistive/device testing |
| Sync conflicts | High | Reconciliation plan |
| External provider dependency | High | Adapter architecture, staged release |

---

## 23. Implementation Roadmap

### Phase 0 — Foundations

Brand clearance; new Ranga project; version control and release CI; review of Menya as a reference; USSD menu verification; domain and schema design; design system. **Exit:** approved backlog and technical baseline.

### Phase 1 — Payments-First MVP

Navigation, Home, Pay composer, keypad, suggested amounts, beneficiary and eligible source selection, review, USSD handoff, accurate payment states; full account/transaction/ledger requirements from MVP plan, including Activities. **Exit:** supported payments initiate safely, ledger remains accurate.

### Phase 2 — Financial Improvements

Reconciliation, Insights, recurring payments, categorization, account summaries, improved recipient management. **Exit:** coherent financial understanding backed by ledger.

### Phase 3 — Expanded Payment Ecosystem

Subject to licensing/partners: additional MoMo providers, bills, airtime, QR, bank initiation, authoritative status/reconciliation. **Exit:** each rail clears functional/security/regulatory/operational checks.

### Phase 4 — Connected and Shared Finance

Authorized aggregation, automated categorization, sync, household views, cross-account insights, financial automation.

---

## 24. Initial Release Acceptance Gates

- [ ] Ranga branding decision approved (subject to clearance).
- [ ] Ranga's own schema migrations preserve data across app upgrades.
- [ ] Home offers immediate Send Money.
- [ ] All released navigation items are functional.
- [ ] Pay has recipient and funding-source selection.
- [ ] Pay has centered amount, suggestions, and accessible persistent keypad.
- [ ] Invalid amounts cannot proceed.
- [ ] Review clearly shows recipient, source, amount, known fees.
- [ ] USSD initiation requires deliberate confirmation.
- [ ] Handoff is never automatically claimed as completed payment.
- [ ] Unverified attempts do not silently change balances.
- [ ] Duplicate attempts/postings are prevented.
- [ ] Accounts, transactions, and ledger work without network access.
- [ ] Compact-device/accessibility tests pass.
- [ ] Sensitive content is excluded from diagnostic logs.
- [ ] Applicable regulatory/distribution requirements reviewed.
- [ ] Backups, rollback, and recovery documented.

---

## 25. Open Product Decisions

| ID | Decision | Proposed default |
|---|---|---|
| DEC-001 | Commercial brand | Ranga pending clearance |
| DEC-002 | Initial payment provider | MTN MoMo USSD, menus verified for Ranga |
| DEC-003 | Only one eligible source | Preselect; allow inspection |
| DEC-004 | No confirmation | Awaiting confirmation |
| DEC-005 | User reports result | **Decided:** mark as user-reported and post to the ledger |
| DEC-006 | Default tab | Home |
| DEC-007 | More behavior | Dedicated directory |
| DEC-008 | Default theme | Light |
| DEC-009 | Dark mode | Same design tokens, alternate values |
| DEC-010 | Family sharing | Post-MVP |
| DEC-011 | Sync | Local-first, controlled |
| DEC-012 | Fees | Verified estimates; otherwise disclose uncertainty |
| DEC-013 | Payment connectivity | Licensed PSP/bank partners after legal review |
| DEC-014 | MVP navigation | **Decided:** five tabs, Home, Insights, Pay, Activities, and More, with Pay as a wider pill in the middle: solid green on other screens, and pale green while it's open. The open tab has a soft pill behind its icon and label. The app opens on Home. Insights says plainly that it's coming until it's built. |
| DEC-015 | Codebase | **Decided:** standalone; Menya is a reference only |
| DEC-016 | Ledger model | **Decided:** double-entry; beneficiaries are not ledger accounts |
| DEC-017 | Matched provider message | **Decided:** posts the payment, labeled *Confirmed by message* |
| DEC-018 | Source of Home "Coming up" | Manual planned payments, with no automation (P1) |
| DEC-019 | Menya users and data | No migration in MVP; the two apps can be installed side by side |
| DEC-020 | Airtime in MVP | Shown as unavailable unless added to MVP scope |
| DEC-021 | Pay forward action | **Decided:** The keypad has a forward key, as in the Pay mockup, alongside Continue. It moves from the number to the amount, then continues. |
| DEC-022 | Ways of paying | **Decided:** a payment orchestrator with swappable rails. USSD first, then APIs and other institutions. |
| DEC-023 | References | **Decided:** every transaction and payment has a short reference, such as `RNG-7K3F9Q2M`, including manual ones |
| DEC-024 | Expenses and payments | **Decided:** all spending is a Payment, and who was paid is required. Transactions already saved as expenses stay as they are and read as payments. |
| DEC-025 | Balance wording | **Decided:** screens say "Balance", not "Tracked balance". Balances still come from the ledger, not from a provider. |
| DEC-026 | App lock | **Decided:** an optional fingerprint lock in Settings, off by default. It locks on opening and after one minute away, and falls back to the phone's PIN or pattern. |
| DEC-027 | Activities calendar | **Decided:** Activities shows one month at a time, with a grid of its days. Tapping a day shows that day, and the totals stay on the whole month. Search looks through every date. |
| DEC-028 | Bank account beneficiaries | **Decided:** a beneficiary can be saved with a bank account at one of ten banks, listed under Provider with the wallets. A bank goes with a bank account, and a wallet with a phone number or merchant code. The same account number can be saved at two different banks. |
| DEC-029 | Momo and eKash | **Decided:** Pay offers Momo, which reaches MTN numbers through `*182*1*1*`, and eKash, which reaches Airtel numbers and bank accounts through `*182*1*2*`. The destination decides which one a payment uses, so nothing extra is saved with it. |
| DEC-030 | Merchant payments | **Decided:** the Pay screen offers Send money and Pay. Pay has a Merchant option, which pays a typed or saved MTN merchant code through `*182*8*1*`, code then amount. MTN's fee table doesn't cover merchants, so the fee stays unknown. |
| DEC-031 | Provider logos | **Decided:** providers show their logo in a rounded white frame in the Provider choices, on accounts, and on beneficiary details. A provider without a logo keeps its icon. Bank, savings and card accounts choose from the listed banks or Other. The logos need trademark clearance before launch. |
| DEC-032 | Paying from other accounts | **Decided:** Pay lists every active account under From account. Choosing one Ranga can't pay from blocks the rest of the screen and says support is coming. Pay starts on an account that can pay. |
| DEC-033 | First-time setup | **Decided:** the first open asks for an MTN MoMo account, then to turn on the fingerprint. Either can be skipped. It shows once, and never to someone who already has accounts. A welcome screen comes first. |
| DEC-046 | Adaptive sizing | **Decided:** spaces and the main controls follow the window's logical size, in three `RangaSizes` sets (§13.5), instead of shrinking everything. Text is at Material's full size, Android's text size setting always applies, and every control keeps a 48dp touch target. This replaces the earlier compact layout, which shrank text to 84%. |
| DEC-045 | Account actions | **Decided:** an account's screen has Add transaction, Pay, Transfer, Reconcile, and Edit as buttons. Reconcile replaces Adjust balance: it sets the balance to what the account really holds, recorded as a balance adjustment. Pay opens from that account. |
| DEC-044 | Fees filter | **Decided:** the Fees pill in Activities shows every transaction with a fee, including fees inside a payment or transfer, at the fee's amount. A reversal that gave the fee back removes it. |
| DEC-043 | Buying airtime | **Decided:** under Pay, beside Merchant, and from Home's Airtime action, for the person's own number or someone else's, by USSD. For their own number, the field shows the number from their profile and can't be changed. It's filed under Airtime and internet. Buying airtime and paying a merchant are free, as confirmed by the person who uses them. The message doesn't say which number, so it matches on amount and time among airtime purchases only. |
| DEC-042 | Several destinations | **Decided:** a beneficiary can have several numbers, accounts, and merchant codes, under different providers. They're added, changed, and removed from the beneficiary's details, and each must be free across all beneficiaries. The first is the main one. Paying someone with several asks which, from Pay, Quick send, or their details. Archiving keeps them all, and restoring brings back the ones they had then. |
| DEC-041 | Profile | **Decided:** first-time setup also asks for the person's name and MTN number, and the number's last 4 digits go on the MoMo account. A Profile screen, opened from Home's profile button and from More, shows and edits them, and holds the theme, fingerprint, and message-reading settings, replacing Settings, with the app's name and version at the bottom. They're kept in secure storage on the phone. |
| DEC-040 | Money moved outside Ranga | **Decided:** a message about money with no payment waiting updates the account it's about, labeled *Confirmed by message*. That includes accepting a company's request to pay, which can't settle a waiting payment, as Ranga didn't start it. Each message speaks only for its own account: M-Money's for the wallet, BKeBANK's for the bank account, matched by the number saved on it. Two messages about one movement between the person's own accounts make one transfer, in either order, within 10 minutes. A message from before the account was added is ignored, and one matching something entered by hand isn't counted again. A message that could be several waiting payments changes nothing. |
| DEC-039 | Paying your own bank account | **Decided:** a payment to a bank account is a transfer when one tracked account clearly is that account: same bank, and the number saved on it is how the account number ends, with at least 4 digits. The tracked balance goes up when the payment is confirmed, by MTN's message, the bank's message, or the person, and only the fee leaves net worth. The bank's own message also confirms such a payment, |
| DEC-038 | Reading provider messages | **Decided:** Ranga reads MTN's messages from the notifications of the phone's SMS app, with notification access turned on in Settings, rather than asking for SMS permission. Only text from the senders M-Money and BKeBANK that starts with one of their prefixes about money leaves the Android side, and nothing is stored there. A message settles a payment only if it matches exactly one on amount, destination, and time, and the fee in it is the one recorded. While it waits, the payment screen shows a loader and a countdown for up to 5 minutes, then asks them, and they can stop waiting at any time, or resend the request after a warning about paying twice. The person's own answer stays as the fallback. MTN's message about a bank payment has no account number, so it must name the same bank and share a word with the saved name. So far it reads MTN's messages for money sent to a MoMo number, a bank account, or a merchant, whose code is matched with or without leading zeros, and for buying airtime. |
| DEC-037 | Pasting a number on Pay | **Decided:** long-pressing the recipient card offers Paste, as Pay has no text field. The clipboard is read only once Paste is chosen. |
| DEC-036 | Dark mode | **Decided:** a switch in Settings, off by default, that doesn't follow the phone's setting. The background and surfaces are one neutral black, `#121212`, with no tint. Green stays on the net-worth card and accents, using a lighter green for icons and links. |
| DEC-035 | Splash screen | **Decided:** the wordmark with loading dots, for at least 1.2 seconds and until the data has opened. Android's own launch screen shows only the background, so nothing jumps. |
| DEC-034 | Home | **Decided:** follows the newer Home mockup: net worth with assets and liabilities, a balance-hiding control, swipeable accounts, quick send, and quick actions, then the 5 latest transactions without opening balances. Planned payments come later. Scan QR, Airtime, and notifications look unavailable until they work. |

---

## 26. Definition of Done

A feature is done only when requirements and acceptance tests pass; business logic has test coverage; UI follows the Ranga system; accessibility, errors, security, privacy and performance are evaluated; documentation updated; existing Ranga financial data and capabilities have not regressed.

---

## 27. Product Direction Summary

Ranga is not another expense tracker with a payment button. It is a **financial application users open to move money and continue using to understand their financial lives**.

Payment initiation drives the experience. Accounts provide context. Activities preserve history. Insights provide understanding, **after MVP**. Financial management delivers ongoing value, all within a privacy-conscious, secure, extensible architecture.

---

**End of PRD — Version 1.0**
