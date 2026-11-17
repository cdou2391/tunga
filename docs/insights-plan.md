# Insights plan

The Insights tab is a placeholder today. This plan sets out what it shows, how each figure is worked out, and in what order it's built. It includes the reviews of 17 November 2026. Every statement about how the app works today was checked against the code. Where a figure can't be worked out reliably from the data Ranga stores, the plan says so.

Goal: within a few seconds, show what came in, what went out, what's still due, and what changed.

## What the code does today

These facts shape the rules below.

- **Transactions.** A `TRANSFER` is only ever between your own accounts, or between a loan and an account. Money to anyone else is a `PAYMENT` or `EXPENSE` with a category.
- **Activity's totals.** "Spent this month" and "Received this month" come from `summarizeActivity` (`lib/transactions/activity_summary.dart`). For all accounts, it skips:
  - every transfer, including its `FEE` lines;
  - opening balances and adjustments.
  Refunds and reversals reduce what they correct. It uses device-local month boundaries and only adds up lines on tracked accounts.
- **Payments.** One is posted only once it completes, when you say it went through or a text confirms it (`_settleAsCompleted` in `payment_orchestrator.dart`). Failed and cancelled payments never reach the ledger.
- **Fees.** A fee is a `FEE` line on the same transaction (payments and transfers), or a separate `FEE` transaction read from a text (`recordFeeFromMessage`). A fee from a text isn't always tied to its payment.
- **Loans.** Each loan has its own liability account, which isn't a tracked account. So loan lines never appear in Activity's lines.
- **Loan repayments.** A repayment is an ordinary payment in the Loan repayment expense category, listed in `loan_repayments`. Activity counts all of it as Spent, by design (see the comment on schema v19).
  - The principal part reduces the loan through a linked `ADJUSTMENT` against the "Loan principal repaid" equity account. That happens only once a split is known.
  - A split is either given (the balance after, or the principal), or worked out from the loan's rate. A worked-out split has `is_estimated = 1`.
  - A repayment with no split leaves the loan's balance unchanged.
- **Loan money received.** It arrives one of two ways:
  - When a loan is added with the account it went into, a `TRANSFER` from the loan account. Activity skips it.
  - A payout read from a text. It stays an `INCOME` transaction in the Loan received category, listed in `loan_payouts`. Activity counts it as **Received**.
- **Planned payments.**
  - Schedules are kept in dated segments, so past due dates can be worked out again.
  - Pauses are kept with their dates.
  - An occurrence is stored only once something happens to it: settled at a different amount, skipped, or cancelled.
  - Settlements link a transaction and an amount to one occurrence. A reversed transaction stops counting.
  - Status is worked out from today's state.
  - An archived plan shows only occurrences something happened to.
  - Changing a schedule rewrites due dates from the chosen date on, even a past one.
- **Loan installments** are a planned payment of kind `LOAN_INSTALLMENT` with `planned_payments.loan_id` set. There's one per loan (`loanPlan`).
  - Settling one of its occurrences links the payment as a repayment of that loan (`repayLoanOfPlan`).
  - A repayment recorded on its own is only suggested for the installment, never linked by itself.
  - `loans.installment_minor` is only a detail on the loan. Nothing falls due from it.
- **Balances.** `balanceOf` is the ledger balance: what's been recorded, not checked with the bank or MoMo. Account types:
  - `BANK`, `SAVINGS`, `CASH`, `MOBILE_WALLET`, `CREDIT_CARD`, `PREPAID_CARD`, `INVESTMENT` and `OTHER`;
  - each can be archived, or left out of net worth.

## Month figures

One shared class works out these figures. Activity's summary and Insights both read from it, so they can't disagree. It replaces the month totals that `summarizeActivity` produces today.

| Figure | What it is |
|---|---|
| **Received** | Income, less refunds and reversals of income. It leaves out loan payouts (Loan received category, or listed in `loan_payouts`). |
| **Borrowed** | Loan payouts, plus loan-received transfers into a tracked account. |
| **Spent** | Payments and expenses, less refunds and reversals. It includes every `FEE` line, transfer fees too. It leaves out loan payments. |
| **Loan payments** | The non-fee amount of repayments: payments listed in `loan_repayments`, or in the Loan repayment category. A repayment's provider fee goes to Spent and Fees, the same as `_repaymentPaid`. |
| **Net** | Received + Borrowed − Spent − Loan payments. This is how much the tracked accounts went up or down, apart from transfers between them, opening balances and corrections. It isn't "saved". |
| **Fees** | Every `FEE` line, net of fee corrections. Also counted inside Spent. |

Rules:

- Nothing disappears. **Received + Borrowed − Spent − Loan payments** must equal the sum of tracked-account lines for the month, excluding:
  - transfers between your own accounts (fees still count);
  - opening balances and adjustments.
  This is a test, run on every test data set.
- Received, Spent and Net never depend on how a repayment splits between principal and interest. That split is often unknown or estimated, so it shows only in the loan details.
- A refund or reversal is classed by the transaction it corrects. Reversing a repayment reduces Loan payments, not Spent.
- Classes come from today's data. If you recategorise or link a repayment later, past months change to match.
- **Month boundaries.** Device-local calendar months, the same as Activity today. Taken from one shared helper.
- **Currencies.** Figures are kept per currency, then added up in RWF:
  - at the rate stored on the transaction (`transaction_conversions`), if there is one;
  - else at the rate book's rate for that day.
  If any rate is missing, the total for that figure says which currency is missing, and no total is shown.

**Changes to Activity in release 1.** Its "Spent this month" and "Received this month" switch to the shared figures:

- Spent goes up by transfer fees, and down by loan payments.
- Received goes down by loan payouts.
- When either is above zero, one short line shows under the two figures: "Loan payments RWF X · Borrowed RWF Y".

Activity's list itself doesn't change.

### Example

In one month:

- Salary of 850,000.
- A MoMo loan payout of 50,000, read from a text.
- 300,000 of shopping, with 2,000 of fees.
- A car loan repayment of 150,000 plus a 500 MoMo fee. The lender says 120,000 of it was principal.
- A 20,000 repayment of the MoMo loan, with no split known and no rate set.

| Figure | Amount |
|---|---|
| Received | 850,000 |
| Borrowed | 50,000 |
| Spent | 302,500 (300,000 + 2,000 fees + 500 repayment fee) |
| Loan payments | 170,000 |
| Net | 850,000 + 50,000 − 302,500 − 170,000 = **427,500** |
| Check: money in minus money out across accounts | 900,000 − 472,500 = 427,500 ✓ |

The loan details for the same month show:

- **Car loan:** principal repaid 120,000 (confirmed), interest 30,000 (confirmed).
- **MoMo loan:** 20,000 paid, split unknown. Its balance stays 50,000, with the note "1 payment not split".

## Loan payments (issue 1)

**Rule.** A loan payment is never assumed to be principal. The full amount always counts in Loan payments, whatever its split.

For each loan and month, four figures are shown, each with its status:

| Figure | Worked out from |
|---|---|
| Paid | The non-fee amount of every repayment linked to the loan that hasn't been reversed |
| Principal repaid | `principal_minor` on repayments with a split. Confirmed where `is_estimated = 0`, estimated where it's `1`. Shown as two numbers, never added together unlabelled |
| Interest and fees | Paid minus principal, for repayments with a split. It takes the same status as the split. The provider's transfer fee isn't in it: that's under Fees |
| Split unknown | The amount and count of repayments with no split |

There's also a fifth figure: payments in the Loan repayment category that aren't linked to any loan. They count in Loan payments for the month, and show as "Not linked to a loan" with a link to link them.

**What's left on a loan** is the loan account's ledger balance, which is what the app shows today.

- Confirmed and estimated splits reduce it. When any estimated split is included, it says "Includes estimated splits".
- An unsplit payment doesn't reduce it. When there are any, it says "N payments not split. What's left may be lower". This matches how the ledger already treats them, so nothing is guessed.
- No payoff date is shown.

**Model changes.** None. The data already exists in `loan_repayments`, `loan_payouts` and the loan accounts.

- **Repository.** A query in `ledger_loans.dart` for repayments in a date range, with paid, principal, `is_estimated` and the reversal flag. The existing `loanRepayments` returns all of a loan's repayments and is enough to start.

**Release.**
- Release 1: the month figures (Loan payments and Borrowed apart from Spent and Received), and the Activity change.
- Release 3: the loan details (principal, interest, split unknown).

**Tests.**
- A repayment with a given split, one with an estimated split, and one with no split.
- An unlinked repayment by category.
- A repayment with a provider fee.
- Reversing a repayment, a partial refund, and changing a split afterwards (the old principal posting is reversed).
- A loan in USD repaid from an RWF account.
- A loan payout by text, and a loan received into an account.
- The money-in-minus-money-out check passes in every case.

## Still due, by month (issue 2)

The month switcher goes back to the month of the first transaction, and forward to the current month only. Future months stay on the Planned payments screen, which already shows them. Insights makes no forecasts.

**Current month.**

- **Due this month:** what's left on occurrences due from the 1st to the month's end that are still open (upcoming, due, partly paid or overdue). For each one, what's left is the expected amount minus what's been settled. Shown with how many there are.
- **Overdue from earlier months:** shown apart, with its total and count.
- **Next due date:** the next occurrence still waiting for money.
- **Against recorded balances:** due this month plus overdue, compared with the recorded balances of wallets, bank accounts, cash and prepaid cards that aren't archived and count in net worth. Savings, investments, credit cards and other accounts are left out.
  - The line always says **recorded**: "Covered by recorded balances", or "RWF 25,000 more than recorded balances" in amber.
  - It's compared per currency. Other currencies are converted at the rate book's rate. If a rate is missing, there's no comparison: "No rate for USD".
- Taken from `PlannedBook.openUpTo(monthEnd)`, split by due date.

**Past month.**

- Every occurrence due that month, with:
  - **Paid by the month's end:** settled by transactions dated on or before the month's last day, by each transaction's `occurred_at`.
  - **Paid later:** settled by a transaction dated after the month, shown with that date.
  - **Partly paid:** settled for less than the expected amount, with what's left.
  - **Skipped or cancelled:** shown as such, with no date, since only the time of the choice is stored.
  - **Unpaid:** still open today.
- No comparison with balances. There's no reliable record of past balances by day for this, and today's balances would mislead.

**Limits.** What the stored data can and can't support:

- An archived plan's untouched past occurrences aren't stored, so they can't be shown. The section says "Archived plans show only what was paid, skipped or cancelled".
- Changing a schedule from a past date rewrites that plan's past due dates. Insights shows the schedule as it is now.
- "Paid by the month's end" goes by the payment's date, not by when it was linked. That's the meaningful date, and it's stored.
- A planned payment's title and category are as they are now, not as they were then.

These limits don't justify a schema change: archiving a plan and backdating a schedule are rare. If they become a problem, the smallest fix is to store an occurrence row whenever a plan is archived, for its past open occurrences.

**Model changes.** None.

- **Repository.** `PlannedBook.settlementsBetween(from, to)`: settlements whose occurrences fall due in the range, with each transaction's `occurred_at` and reversal flag. A small query on the existing tables.

**Release.** Release 1.

**Tests.**
- An occurrence paid on time, paid late (in the next month), partly paid, skipped and overdue.
- A settling transaction later reversed.
- An occurrence settled by two transactions in different months.
- An archived plan.
- A paused plan.
- A plan whose schedule changed mid-month.
- A plan in USD with and without a rate.
- The current month with only overdue items.
- A month with no plans: the section is hidden.

## Expected income

Planned income (0.39.0) is a plan whose direction is income: money expected into an account, such as a salary, a gift or money someone pays back. It's settled only by money received. Insights uses it only where it looks ahead or back at plans. The month figures don't change: Net, Received, Spent, the share bar and Where it went count only money that moved, the same way Activity does. Expected income is a planned amount, not a forecast, and it's never added into them.

**Current month.**

- **Still due card.** What's still due stays payments only. Expected income is a second step after recorded balances:
  - Balances alone cover what's due: "Covered by recorded balances", as before.
  - Balances plus income expected in time cover it: "Covered once Salary arrives · 25 Nov", naming the last expected income needed.
  - Neither does: "RWF 25,000 short, even with expected income", in amber.
  - Without income expected this month, the badge is as before.
- **Timing.** Income counts only towards payments due on or after the day it's expected. The card walks through the month's dates in order: overdue payments first, then each day's expected income, then that day's payments. It's covered if the running total never goes below zero. Income expected earlier in the month and still not received counts as arriving today.
- **Which income.** Open income occurrences due from the 1st to the month's end, with what's left on each. Late income from earlier months isn't counted.
- **Net hero.** Under the subtitle, one line: "RWF 500,000 still expected", plus "· RWF 150,000 still due" when something is due. It only shows when income is expected.
- **Currencies.** Converted at the latest rates, as owed and recorded are. A missing rate means no comparison, as before.

**Past month.**

- The card lists income expected that month under its own heading, "Expected in November", after the payments:
  - **Received by the month's end**, **Received later** (with its date), **Partly received**, **Skipped**, **Cancelled**, or **Not received**.
- The same settlement lookup as payments, by each transaction's `occurred_at`.

**Hide amounts.** Every new amount is hidden and spoken as hidden, like the rest.

**Model changes.** None. `CurrentDue` gains the expected occurrences and the coverage; `StillDue` gains the past month's income outcomes.

**Tests.**
- Covered by balances alone.
- Covered only once income arrives, naming that income.
- Income expected after the payment's due date doesn't cover it.
- Short even with expected income.
- Late income from this month counts as arriving today.
- Net hero line with and without anything due.
- A past month: income received on time, late, partly and not at all.
- Hidden amounts.

## Loan installments and planned payments (issue 3)

**What links them today.** A stable link already exists. A loan's installments are its planned payment: kind `LOAN_INSTALLMENT`, with `planned_payments.loan_id` set, one per loan. They're one obligation, not two, so they're never counted twice.

**Rule.** Obligations are counted by planned payment and due date (`plan_id`, `due_on`), and only from `PlannedBook`.

- `loans.installment_minor` is never used as an obligation.
- Nothing is matched up by amount, date or title. Two plans for the same amount on the same day are two obligations.

**A plan you made yourself for a loan.** For example, a "Car loan" plan with no `loan_id`.

- It counts as its own obligation, because nothing proves it's the same as the loan's installments.
- If the loan also has installments set, both show. That's what the data says, and the person can tell.
- Smallest fix: on the plan's edit screen, a "Repays a loan" choice that sets `loan_id` and kind `LOAN_INSTALLMENT`.
  - It's refused when that loan already has an installment plan, keeping one plan per loan.
  - From then on, settling the plan links the payment as a repayment of that loan, the same as built-in installments.
  - The `loan_id` column exists already (schema v20), so there's **no migration**, and older backups load as they are.

**Settlements.** A payment that settles an installment is linked as that loan's repayment. That already happens through `repayLoanOfPlan`.

- Its amount then counts once in Loan payments, by transaction, and once against the occurrence, by settlement. Those are different figures, so they aren't added together.
- A repayment recorded on its own still only settles the installment once the person confirms the suggestion.

**Release.**
- Release 1: counting by plan identity in Still due.
- Release 3: the "Repays a loan" choice, alongside the loan details.

**Tests.**
- A loan with installments and no other plan: counted once.
- A loan with installments plus a hand-made plan for the same amount: both counted, as separate obligations.
- Two plans with the same amount and day: both counted.
- Linking a hand-made plan to a loan, and being refused when the loan already has installments.
- Settling an installment links the repayment, once.

## Recurring spending and commitments (issue 4)

**Decision.** No combined fixed-cost ratio. It would mix planned and actual amounts, and principal with spending. It's replaced by two figures that each compare like with like.

1. **Upcoming commitments** is Still due for the current month (above): unpaid obligations against recorded spendable balances. Release 1.

2. **Recurring spending** (release 3): the part of the month's Spent that paid a recurring planned payment.
   - **Counts:** a transaction dated in the month that counts in Spent, for the amount it settled against occurrences whose schedule segment repeats (weekly, monthly or yearly).
   - Each transaction counts for no more than its Spent amount, and only once even if it settled more than one occurrence.
   - Settlements against loan installments are left out, since they're Loan payments, not Spent. One-off plans are left out too.
   - **Denominator:** Spent for the same month. Both are actual amounts, dated by the transaction.
   - Shown as "RWF 180,000 of RWF 302,500 spent went to recurring payments (60%)", with "Counts only payments linked to a planned payment".

**What isn't counted.**
- A transaction isn't recurring because of its category (Bills or Subscriptions), or because the same name or amount repeats. Without a settlement, there's no evidence.
- With no recurring plans, or no settled payments that month, the figure is hidden. Nothing else changes for people who don't use plans or loans.

**Currencies.** A settlement is in the plan's currency. When the transaction was in another currency, its stored conversion is used. Without one, that transaction is left out and the figure says it's incomplete.

**Model changes.** None. It uses `settlementsBetween` from issue 2, with the schedule segment for each due date.

**Tests.**
- A monthly plan settled in full, settled partly, and settled by two payments.
- One payment settling two occurrences.
- A loan installment settlement (left out).
- A one-off plan (left out).
- A payment in Bills not linked to a plan (left out).
- A reversed settling payment.
- No plans at all: hidden.

## What to show

| Insight | Release |
|---|---|
| Month summary: Received, Spent, Net, with Loan payments and Borrowed when above zero | 1 |
| Still due: current month against recorded balances, past months by outcome | 1 |
| Where it went: Spent by category, with Uncategorised always shown | 1 |
| Spending pace: this month against the same days last month | 1 |
| Fees: total, count, average per charged transaction | 1 |
| Income and spending, last 6 full months | 2 |
| Biggest changes: categories well above or below their average | 2 |
| Top payees: most paid and most often paid | 2 |
| Fees by account | 2 |
| Net worth, last 6 months, tracked accounts and loans | 3 |
| Loans: paid, principal (confirmed or estimated), interest, split unknown, what's left | 3 |
| Recurring spending | 3 |
| Weekday or time-of-day patterns, payment outcomes | Later |
| Map of spending, budgets, goals, advice, forecasts, payoff dates | No |

## Layout

One scrolling screen. A `‹ November 2026 ›` month switcher sits at the top, with the balance-hiding eye.

1. **Month summary.** Received, Spent, Net. Under them, when above zero: "Loan payments RWF X · Borrowed RWF Y". For the current month, one comparison against the same days of last month: "RWF 40,000 less than by 17 October".
2. **Still due.** As described for the current or a past month. Tapping it opens Planned payments.
3. **Where it went.** One horizontal bar per category, biggest first, each with its amount and share. The top 5 show, then "See all". Loan repayment isn't a category here: it's under Loan payments. Tapping a category opens Activity for that month and category.
4. **Pace.** Running Spent this month in evergreen, and last month in light grey, over the same days. Last month's line is hidden without history. No forecast.
5. **Fees.** The total, how many transactions were charged, and the average per charged transaction.
6. **More.** Rows that open their own screens as each release lands: Income and spending, Top payees, Net worth, Loans.

Design: flat and plain, the same as the rest of Ranga. Bars, not pies. Colour is never the only signal. Each chart has a spoken summary. The eye hides every amount, including chart labels and spoken text. Works at large text, on small phones, and in dark mode.

Labels: **estimated** for worked-out loan splits, **recorded** for balances, and **unavailable** with a reason (a missing rate, not enough history). A section with nothing to show is hidden. A 0 means a real zero.

## Engineering rules

- One analytics class takes the ledger, the planned book and a month, and returns every figure above. `activities_screen.dart` and Insights both use it. `summarizeActivity` becomes part of it or is replaced, never kept as a second set of rules.
- Classification by transaction:
  - own transfer;
  - loan received (a transfer against a loan account, or a loan payout);
  - loan payment (in `loan_repayments`, or the Loan repayment category);
  - income;
  - spending;
  - fee;
  - correction, classed by the transaction it corrects;
  - opening balance or adjustment (left out).
- Work out figures when the month or the data changes, never in `build()`. Cache the selected month.
- Every figure can list the transactions behind it. Tests use that to check totals.
- Charts are small `CustomPainter`s with semantics.
- All on the phone. No AI. Observations come from fixed rules: a change shows only with 3 full months of history, at least 25% off the average, and at least RWF 5,000.

## Order

**Release 1: overview**

1. The analytics class and its classification, with the money-in-minus-money-out check.
2. Switch Activity's summary to it: transfer fees in Spent, loan payments and loan payouts shown on their own.
3. `PlannedBook.settlementsBetween`.
4. The month switcher (first transaction's month to now) and the eye.
5. Month summary.
6. Still due, for the current month and past months.
7. Where it went, with the link into Activity.
8. Pace.
9. Fees.
10. Empty, short-history and missing-rate states. Replace the placeholder, then ship as a patch. No schema change.

**Release 2: trends.** Income and spending over 6 months, biggest changes, top payees (grouped by beneficiary, else by exact name; never by similar names), fees by account.

**Release 3: progress.** Net worth history rebuilt from the ledger at each month end, the loan details, the "Repays a loan" choice on plans, recurring spending.

## Acceptance

- Activity's summary and Insights show the same Received and Spent for any month.
- Received + Borrowed − Spent − Loan payments equals the month's account movements, on every test data set.
- No repayment is counted as principal without a split. Estimated splits are labelled. Unsplit payments are counted and named.
- What's left on a loan matches the Loans screen.
- Still due never compares a past month with balances. The current month says "recorded".
- No obligation is counted twice. No two obligations are merged.
- Recurring spending counts only settled payments, and never exceeds Spent.
- Failed or cancelled payments never appear. Refunds and reversals land in the month they happen. A backdated entry changes its own month.
- Months of 28, 29, 30 and 31 days. A month with no income. A month with only transfers. A device in another time zone, which gives the same months as Activity.
- A missing rate gives "unavailable", never a partial total presented as complete.
- Every amount follows the eye. Large text, small phones and dark mode are covered.

## Review notes not taken

- **"Statistically meaningful" changes.** A few months of one person's spending can't support statistics. Fixed thresholds stand in for it.
- **External transfers classed by purpose.** Ranga has none: money to someone else is always a payment with a category.
- **Interest as Spent.** It's left out of the top-line figures on purpose. It's often estimated, and Spent shouldn't move when a split is corrected. Interest shows in the loan details, labelled confirmed or estimated.
