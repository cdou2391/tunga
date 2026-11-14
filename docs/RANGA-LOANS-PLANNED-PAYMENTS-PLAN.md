# Ranga Loans and Planned Payments Plan

How Ranga adds planned payments and loans on top of what it already has. It
replaces the generic proposal in
[RANGA-LOANS-PLANNED-PAYMENTS-IMPLEMENTATION-PLAN.md](RANGA-LOANS-PLANNED-PAYMENTS-IMPLEMENTATION-PLAN.md),
keeping its rules and fitting them to Ranga's ledger, payments, text reading and
Notifications. Insights stays out of scope.

## Tracker

| Phase | What | Status |
|---|---|---|
| 1 | Planned payments: data and due dates | Done |
| 2 | Planned payments: screens, Pay, Record and Link | Done |
| 3 | Planned payments: Home, Notifications and text suggestions | Done |
| 4 | Loans: setup and posting | Done |
| 5 | Loans: installments and MoMo loan texts | Done (entering a lender's whole schedule ahead is left) |
| 6 | Phone reminders | In progress |
| 7 | QA, docs and release | In progress |

Statuses: Not started, In progress, Done, Blocked. Tick tasks as they land; note
the commit or release beside the ones that need it.

## Rules that never bend

1. A plan never changes a balance. Only posted ledger transactions do.
2. One real movement exists once in the ledger, however many plans or loans it
   settles.
3. A pending, failed or cancelled payment never settles anything.
4. A loan repayment counts as spending in full, under the Loan repayment
   category. The loan's balance goes down by the principal part only, so it
   matches the lender's figure. A loan received isn't income.
5. A transaction confirmed by the person stays "user-reported"; only a text
   confirms it.
6. History is never rewritten: corrections are reversals or new linked
   transactions, as today.

## Decisions

| Decision | Why | Status |
|---|---|---|
| Reminders are in-app first: Home, Notifications and the bell. Phone notifications come later (Phase 6). | Phone notifications need a native plugin, Android's notification permission, a full release and a privacy policy update. | Agreed |
| A text that matches a planned payment is always a suggestion, confirmed in Notifications → To confirm. Nothing is linked by itself. | Your call. | Agreed |
| A MoMo loan repayment text uses the matched installment's principal, interest and fee split. Unmatched, it's all principal and waits in To confirm. | Texts give only a total. | Agreed |
| Past MoMo loan repayments recorded as spending stay as they are when a loan is added. | Your call. | Agreed |
| A loan is its own entity with its own screens, not an account type. Behind it is a liability ledger account that only the loan uses, so its outstanding principal still comes from the ledger. | Your call. It also avoids rebuilding the accounts table. | Agreed |
| A repayment counts as spending for its full amount, under a built-in Loan repayment category. The loan's balance goes down by principal only. | Your call: what you pay is what you spend, and the loan still matches the lender. A fixed installment (such as RWF 569,669) is principal plus interest, and the principal share grows each month. | Agreed |
| The principal part of a repayment comes from the lender's figure: the person enters the balance after the payment (as lenders' schedules show), and principal is the old balance minus the new. Entering principal directly also works. | No interest maths in Ranga; the lender's own numbers decide. | Agreed |
| Outstanding loans count in net worth as debt. They don't appear in the Accounts list. | Net worth should be true; Accounts lists what you hold. | Agreed |
| Money received from a loan isn't income: the account goes up, and so does the loan. | It's borrowed, not earned. | Agreed |
| A monthly date that doesn't exist (29–31) falls on the month's last day. | Rent on the 31st is still paid in February. | Agreed |
| An occurrence can be settled for more or less than planned, with "Amount was different" rather than staying partly paid. | Bills and family support vary. | Agreed |
| Extra or early loan repayments ask each time: reduce principal, settle the next installment, or leave unapplied. | No silent schedule changes. | Agreed |
| With a rate, Ranga works out each repayment's interest: what's left × the yearly rate ÷ 365 × the days since the previous repayment (or since the loan was received, or its last repayment before it was added). The loan goes down by the rest. The lender's balance after, when entered, replaces it. Without a rate or a day to count from, the split is entered. | Changed 14 Nov 2026: your call. Checked against a real loan, it matched the first repayment exactly and was 82 RWF off after three. | Agreed |
| A planned payment whose source account is archived asks for a new one before Pay. | Archived accounts can't start payments. | Agreed |
| Due dates are calendar dates in Rwandan time. | Rwanda has one fixed time zone, and texts use it. | Agreed |

## How it fits what Ranga has

| Need | Ranga already has | New work |
|---|---|---|
| Storing plans | The encrypted database, migrations, backup and restore, all-or-nothing saves | Tables, reached through the ledger like beneficiaries (`ledger.plans`, `ledger.loans`) |
| Repeats | — | A small due-date function: once, weekly, monthly, yearly, with month-end and leap years. No generator: an occurrence is saved only once something happens to it (settled, skipped, amount changed) |
| Settling | Permanent transactions; the claims table that stops one text counting twice | A settlements table linking occurrences to existing transactions, with allocated amounts |
| Suggesting matches | Beneficiary matching; amount-and-time matching; To confirm | Occurrence candidates scored by beneficiary, amount and due window |
| Paying | Pay, USSD, payment intents, evidence states | A planned occurrence attached to the intent; linked once its transaction posts |
| Loans' balance | Liability ledger accounts; opening balances against equity; transfers with fees; reversals | The loan entity and its hidden liability account |
| Loan texts | MoMo repayment texts are read today, as spending | Routed to the loan as a repayment |
| Showing what's due | Home, Notifications, the bell | "Coming up" and "Due" sections |

## Data (schema v18 for planned payments, v19 for loans)

- `planned_payments`: id, kind (`one_time`, `recurring`, `loan_installment`),
  title, amount and currency, first due date, repeat (`once`, `weekly`,
  `monthly`, `yearly`), end date, beneficiary, category, source account, loan
  (for installments), status (`active`, `paused`, `archived`), created and
  updated.
- `planned_occurrences`: planned payment, due date (the occurrence's key, unique
  together), amount override, state (`skipped`, `cancelled`, `settled_different`)
  and note. Only occurrences something happened to are stored.
- `planned_settlements`: occurrence, transaction, allocated amount and currency,
  created. Unique per (occurrence, transaction); the sum allocated from one
  transaction can't exceed its amount.
- `loans`: id, lender, name, currency, liability ledger account, original
  principal, started on, rate (optional, for display), installment amount and
  frequency (optional), repaid-from provider (such as MTN MoMo, for texts),
  status (`active`, `closed`), notes.
- `loan_installments`: loan, planned payment (`loan_installment` kind), due date,
  principal, interest and fee parts.
- `loan_repayments`: transaction, loan, installment (optional), principal,
  interest and fee applied. Unique per transaction.
- Payment intents gain an optional planned occurrence.

States like upcoming, due, overdue and partly paid aren't stored: they're worked
out from today, the due date and what's been settled.

## Phase 1 — Planned payments: data and due dates

- [x] Schema v18 tables and ledger access (`ledger.plans`). It replaces an unused `planned_payments` table from the first schema. A plan's schedule is kept in stretches (`planned_schedules`), and pauses in `planned_pauses`.
- [x] Built-in expense categories Subscriptions, Bills and Software, each with
  its own icon, added beside the existing ones. They can be renamed or archived
  like any category. One the person already made by that name isn't doubled.
- [x] Due-date function: once, weekly, monthly, yearly; month-end falls on the
  last day; leap years; end dates.
- [x] Occurrences for a date range, merged with stored ones; state worked out
  from settled amounts.
- [x] Settle: link a transaction with an amount; partial and several
  settlements; no over-allocation; unlinking. A reversed transaction stops counting.
- [x] Skip, cancel, "Amount was different", pause, resume, archive.
- [x] Editing a recurring plan changes future occurrences only; past ones keep
  their dates, amounts and settlements.
- [x] Tests: the 31st, February, leap years, end dates, restarts, edits,
  partial and over-allocation, linking never posts anything.

Done when: plans and their occurrences survive restarts and edits, and no
balance ever changes.

## Phase 2 — Planned payments: screens, Pay, Record and Link

- [x] More → Planned payments: Upcoming, Overdue, Done and Archived.
- [x] Create and edit: title, amount, due date, repeat, end date; beneficiary,
  category and source account optional, shown progressively.
- [x] Details: next occurrences, history with linked transactions, Skip, Pay,
  Record, Link.
- [x] Pay now: opens Pay prefilled (beneficiary, amount, source, category); the
  intent carries the occurrence and settles it once its transaction posts.
- [x] Record: opens Add transaction prefilled, category included; links what's
  saved.
- [x] Link existing: lists likely transactions (beneficiary, amount, date), the
  person picks. A linked transaction that's uncategorised takes the plan's
  category; one the person already categorised keeps theirs.
- [x] Transaction details show the plan a transaction settled. (Activities rows don't, to keep them short.)
- [x] Tests: each path settles once; failed or cancelled payments don't; 2×
  text and narrow screens.

Done when: monthly rent can be planned, paid or recorded, and shows as paid
with one transaction in Activities.

## Phase 3 — Planned payments: Home, Notifications and text suggestions

- [x] Home → Coming up: the next due or overdue occurrence (the oldest overdue first), under the existing
  sections.
- [x] Notifications → Due: due and overdue occurrences, with Pay and Record, as
  their own filter, counted on the bell.
- [x] Text suggestions: a transaction recorded from a text that fits an open
  occurrence (to its beneficiary within 10 days, or for exactly what's left within
  3 days) shows in To confirm as "Settles Rent, due 1 Dec?". Confirming links it;
  "Not this" leaves both as they are and isn't asked again (`planned_suggestions_dismissed`).
- [x] Tests: suggestions never link by themselves; one transaction is never
  suggested for two occurrences at once.

## Phase 4 — Loans: setup and posting

- [x] Loans and their hidden liability ledger account (schema v19; `ledger.addLoan`, `ledger.loans()`). A loan's own postings touch no tracked account, so they don't show in Activities.
- [x] Add an existing loan: outstanding principal as its opening balance against
  equity. No income, no cash movement.
- [x] Add a loan received now: a transfer from the loan into the chosen account
  for the amount received. Fees taken from it are recorded as a fee, not
  subtracted from principal.
- [x] Repayment: an ordinary payment, categorised Loan repayment (a new built-in
  category), so all of it is spending. Its principal part is then moved off the
  loan by a linked posting against a "Loan principal repaid" equity account:
  the paying account and spending stay as they are, the loan goes down by the
  principal, and net worth goes down only by the interest. Any payment (typed,
  from a text, or linked) can become a repayment this way without reposting.
- [x] Spending totals and the category breakdown count a repayment's full
  amount under Loan repayment, principal included.
- [x] The principal part is entered as the balance after the payment (or as
  principal); without it, the whole payment waits as "split needed" and the
  loan isn't moved.
- [x] Extra or early repayment asks how to apply it: the next installment, extra (all off the principal), or neither for now. (Phase 5.)
- [x] Reversal restores the loan and unwinds the expenses through the existing
  reversal: reversing a repayment in full reverses its principal posting too.
- [x] Net worth counts outstanding loans as debt; Accounts doesn't list them. A closed loan leaves net worth.
- [x] More → Loans: Active and Closed, with lender, rate and outstanding. (Next due comes with installments, Phase 5.)
- [x] Loan details: original, outstanding, principal repaid, total paid,
  interest paid, rate, maturity date, repayments (tap one to split it); Record
  repayment, Edit, Close. (Schedule and Pay installment come in Phase 5.)
- [x] Tests: opening debt, disbursement, splits balance exactly, partial
  repayments, reversals, closing, spending totals, 2× text.

Done when: an existing loan is onboarded without income, and a repayment
matches the lender. For example, a loan of RWF 28,859,157 at 7.5% with
RWF 569,669 a month: the first repayment, with the balance after it entered as
28,431,807, lowers the paying account by 569,669, adds 569,669 to Loan
repayment spending, and lowers the loan by 427,350 (the other 142,319 is
interest).

## Phase 5 — Loans: installments and MoMo loan texts

- [x] Installments: a fixed repeated amount (such as RWF 569,669 on the 25th
  until the maturity date), or by hand; each is a `loan_installment` planned
  payment. The split is known only once the lender applies the payment, so it's
  entered as the balance after when the installment is paid; a lender's full
  schedule with balances can also be entered ahead (left for later: today the
  split is entered per payment). Installments are a plan linked to the loan
  (schema v20 `planned_payments.loan_id`); closing the loan archives them.
- [x] Installments show once: in the loan, in Planned payments, on Home.
- [x] Paying or recording an installment posts the split repayment and settles
  the occurrence: Pay on the loan, Record from Planned payments or Notifications
  (opens the repayment form), and Pay now, whose payment repays the loan once
  posted. Loans show Next due and their next installments.
- [x] MoMo repayment texts ("…has been used to pay your loan", "Your repayment
  of … for loan id …"): with a matching active loan (repaid from MTN MoMo; by
  lender name when the text gives one), recorded as a repayment from the wallet
  under Loan repayment. It waits in To confirm with the likely installment;
  confirming asks for the balance after (no splits are known ahead yet) and moves
  the loan by the principal. The loan form has "Repaid through MoMo".
- [x] Interest worked out from the rate (schema v21: `loans.interest_from`,
  `loan_repayments.is_estimated`); a split marked "worked out" can be replaced by
  the lender's figure by tapping it.
- [x] Linking an existing transaction to an installment (such as a bank
  transfer to the lender) sets its category to Loan repayment and moves the
  loan by the principal through a linked correction; nothing is posted twice.
- [x] With no matching loan, or two it can't tell between, texts stay as they are today.
- [x] Past repayments recorded as spending aren't changed.
- [x] Tests: text with one loan, two loans, named lender, no loan; suggestion for
  the installment; duplicate texts; paying, extra and next-installment repayments.

## Phase 6 — Phone reminders

- [x] Android alarms and notifications, built in (no plugin); Android 13's
  notification permission is asked when the first reminder is turned on, with a
  way to Settings if it's refused.
- [x] Per plan, on the form ("Remind me"): off, on the day, 1 day before, 3 days
  before, at 9:00 Rwanda time (schema v22: `remind_days`, `remind_amount`).
- [x] The whole list is sent again when the app opens or closes and after a plan
  is saved: edits reschedule, and a due date paid, skipped, paused or archived is
  cancelled and taken down if showing. Keyed by plan and due date, so no
  duplicates. Kept encrypted on the phone and set again after a restart or update.
- [x] No amount unless the person turns on "Show the amount"; the lock screen
  shows only "Payment due" when the phone hides sensitive content.
- [x] The other notifications too, behind one switch in Read Messages ("Phone
  notifications", off by default, asks permission when turned on): MoMo notices
  (posted by Android as they arrive, once even when seen as a text and a
  notification), and new accounts found (the first text about one). While Ranga
  is closed, provider texts give a "N new texts to record · Open Ranga"
  heads-up, cleared when Ranga opens. None show while Ranga is on screen. To
  confirm stays in-app.
- [ ] Privacy policy and data safety updated before release (notifications are
  shown on the phone only; nothing leaves it).
- [x] Full release, not a patch (new permissions and receivers). Released in
  0.29.0.
- [ ] Checked on the Pixel.

## Phase 7 — QA, docs and release

- [x] Migration to v18 on a copy of a real-shaped database; balances identical
  before and after; backup and restore. A year of made-up everyday use at v17
  (five accounts, two currencies, over 500 transactions) upgrades to the
  latest with every account's total, transaction and entry unchanged; a loan
  then works on it, and a backup restored under another key matches
  (`test/data/upgrade_test.dart`).
- [x] A failed save leaves neither half a repayment nor half a settlement. A
  repayment and the installment it settles are now one save, from the loan's
  repayment form, from Pay on a plan, and when a payment from a plan posts. A
  part that fails inside a larger save is undone on its own (savepoints), so a
  posted payment still stands without half a settlement
  (`test/ledger/failed_save_test.dart`).
- [ ] Hundreds of occurrences and loans stay quick.
- [x] 320–412dp widths, 2× text, light and dark: Loans, loan details, Planned
  payments and plan details, with real fonts. At 320dp and 2× text, the next
  payment card's amount, the loan's principal and interest, and detail rows now
  stack, and the Overdue count grows with the text.
- [x] README and About updated.

## Open items

- [x] MoMo loan payouts ("You have received … from Shuga Loan …"): money
  received by text from a name with "loan" in it is offered in To confirm as
  "Loan from …?". Add loan opens the loan form filled in (lender, repaid through
  MoMo) and makes that payout a new loan: the text stays one row, moved to the
  built-in Loan received category, and a hidden linked posting puts it on the
  loan (schema v23: `loan_payouts`, `loan_payouts_dismissed`). Interest counts
  from the day it arrived. Each payout is its own loan. Not a loan leaves it as
  money received. Reversing it takes the loan back off.
- Released since Phase 6: MoMo loan payouts (0.30.0), Home's Coming up row
  lined up (0.30.1), loan details redesigned (0.31.0), and Loans, Planned
  payments and plan details redesigned (0.32.0).
- With several MoMo loans active, a repayment text that names no lender can't
  tell which it repays, so it stays spending until linked by hand.
- Amortization schedules and variable rates: later, once a method and rounding
  rules are chosen.
- Cross-currency loans and plans: follow the existing transfer and estimate
  rules; check once a real case exists.

## Risks

- A loan's figure from the lender may include accrued interest. Ranga's
  outstanding is principal only; show the difference as a note rather than
  changing principal.
- Text suggestions depend on beneficiary matching; plans without a beneficiary
  match on amount and date only, so they're weaker.
- Phone reminders depend on Android's battery rules; they're "around" the time,
  not exact.
