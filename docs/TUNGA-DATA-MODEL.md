# tunga Data Model

| Field | Value |
|---|---|
| Status | Approved |
| Date | 4 November 2026 |
| Covers | RAN-004 (schema design) and the model behind RAN-007 (ledger posting) |
| Storage | Local SQLite, encrypted with SQLCipher |

**Companion documents:** [PRD](./TUNGA-PRD.md), [MVP plan](./TUNGA-MVP-IMPLEMENTATION-PLAN.md)

## 1. Summary

- **Only money that has moved reaches the ledger.** A row in `transactions` means the movement is posted. An unresolved USSD payment lives in `payment_intents` and has no ledger entries, so it can't change a balance.
- **Every transaction balances.** Its entries sum to zero per currency, and the database enforces this.
- **Balances are never stored.** An account's balance is the sum of its entries, so the two can't disagree.
- **History is never edited or deleted.** Amounts are fixed once posted. Mistakes are corrected with a new, linked transaction.
- **A beneficiary can have several active destinations.** A changed or removed one is archived, and payments keep their own copy.
- **One payment posts once.** A unique index stops a payment intent from posting twice, whatever order the user report and the provider message arrive in.

```mermaid
erDiagram
    ledger_accounts ||--o{ ledger_entries : "receives"
    ledger_accounts ||--o| tracked_accounts : "shown as"
    ledger_accounts ||--o| categories : "backs"
    transactions ||--|{ ledger_entries : "contains"
    transactions |o--o| payment_intents : "posted from"
    beneficiaries ||--o{ beneficiary_destinations : "reached at"
    beneficiaries |o--o{ payment_intents : "paid in"
    payment_intents ||--o{ payment_attempts : "dialled as"
    payment_intents ||--o{ payment_status_events : "recorded by"
    tracked_accounts ||--o| funding_sources : "can pay through"
```

## 2. Conventions

| Topic | Rule |
|---|---|
| Money | `INTEGER` in the currency's smallest unit. RWF 50,000 is `50000`; USD 12.50 is `1250`. Never a float. |
| Sign | Positive is a debit, negative is a credit. An asset or expense goes up with a positive entry; a liability or income goes up with a negative one. |
| Displayed balance | Assets show the sum of entries. Liabilities show the sum with its sign flipped, so a debt reads as a positive amount owed. |
| IDs | Time-ordered UUIDs (UUIDv7) as `TEXT`, created on the device. |
| Dates | ISO 8601 UTC text, plus the display time zone from device settings. |
| Tables | `STRICT`, so SQLite rejects a value of the wrong type. `PRAGMA foreign_keys = ON` on every connection. |
| Migrations | Forward-only, numbered with `PRAGMA user_version`, each in one database transaction, with a backup copy of the file first. |

## 3. Ledger

### 3.1 Accounts

`ledger_accounts` holds every account the ledger can post to. Users only see some of them:

| Kind | Examples | Visible as |
|---|---|---|
| `ASSET` | Bank account, MoMo wallet, cash, savings, prepaid card, investment, other | An account (`tracked_accounts`) |
| `LIABILITY` | Credit card; loan (after MVP) | An account (`tracked_accounts`), under Liabilities |
| `INCOME` | Salary, Uncategorized income | A category |
| `EXPENSE` | Rent, Fees, Uncategorized expense | A category |
| `EQUITY` | Opening balances, Balance adjustments, Currency exchange | Nothing; these are internal |

**Beneficiaries, merchant codes, and other people's accounts are not ledger accounts.** They are details on the transaction.

Tracked accounts have one fixed currency. Internal accounts have none, because their entries carry their own, so one Rent category can hold RWF and USD without being duplicated.

Each new database is seeded with these system accounts, found by `system_key`:

| `system_key` | Kind | Used for |
|---|---|---|
| `opening_balances` | `EQUITY` | The other side of an opening balance |
| `balance_adjustments` | `EQUITY` | The other side of a manual balance adjustment |
| `currency_exchange` | `EQUITY` | Balancing a transfer between two currencies |
| `uncategorized_income` | `INCOME` | Income with no category |
| `uncategorized_expense` | `EXPENSE` | Spending with no category |
| `fees` | `EXPENSE` | Provider fees |

Because opening balances and adjustments post to `EQUITY`, they never count as income or spending. Transfers touch only tracked accounts, so they don't count either.

### 3.2 Schema

```sql
CREATE TABLE ledger_accounts (
  id          TEXT NOT NULL PRIMARY KEY,
  kind        TEXT NOT NULL CHECK (kind IN ('ASSET','LIABILITY','EQUITY','INCOME','EXPENSE')),
  name        TEXT NOT NULL,
  currency    TEXT,
  system_key  TEXT UNIQUE,
  created_at  TEXT NOT NULL,
  CHECK ((kind IN ('ASSET','LIABILITY')) = (currency IS NOT NULL))
) STRICT;

CREATE TABLE tracked_accounts (
  ledger_account_id TEXT NOT NULL PRIMARY KEY REFERENCES ledger_accounts(id),
  account_type      TEXT NOT NULL CHECK (account_type IN ('BANK','SAVINGS','CASH','MOBILE_WALLET',
                      'CREDIT_CARD','PREPAID_CARD','INVESTMENT','OTHER')),
  institution       TEXT,
  masked_identifier TEXT,
  color             TEXT,
  icon              TEXT,
  sort_order        INTEGER,
  is_favorite       INTEGER NOT NULL DEFAULT 0 CHECK (is_favorite IN (0,1)),
  archived_at       TEXT,
  updated_at        TEXT NOT NULL
) STRICT;

CREATE TABLE categories (
  id                TEXT NOT NULL PRIMARY KEY,
  ledger_account_id TEXT NOT NULL UNIQUE REFERENCES ledger_accounts(id),
  icon_key          TEXT NOT NULL DEFAULT 'category',  -- added by schema v9
  archived_at       TEXT,
  updated_at        TEXT NOT NULL
) STRICT;

CREATE TABLE transactions (
  id                      TEXT NOT NULL PRIMARY KEY,
  reference               TEXT NOT NULL UNIQUE,  -- enforced by an index and triggers
  type                    TEXT NOT NULL CHECK (type IN ('INCOME','EXPENSE','PAYMENT','TRANSFER',
                            'OPENING_BALANCE','ADJUSTMENT','REFUND','REVERSAL','FEE')),
  occurred_at             TEXT NOT NULL,
  description             TEXT,
  note                    TEXT,
  origin                  TEXT NOT NULL CHECK (origin IN ('MANUAL','IMPORTED','INITIATED')),
  evidence                TEXT NOT NULL CHECK (evidence IN ('USER_RECORDED','USER_REPORTED',
                            'CONFIRMED_BY_MESSAGE','PROVIDER_CONFIRMED')),
  beneficiary_id          TEXT REFERENCES beneficiaries(id),
  counterparty_name       TEXT,
  counterparty_identifier TEXT,
  payment_intent_id       TEXT REFERENCES payment_intents(id),
  reverses_transaction_id TEXT REFERENCES transactions(id),
  related_transaction_id  TEXT REFERENCES transactions(id),
  idempotency_key         TEXT NOT NULL UNIQUE,
  created_at              TEXT NOT NULL,
  updated_at              TEXT NOT NULL
) STRICT;

-- The rule that stops one payment from posting twice.
CREATE UNIQUE INDEX ux_transactions_intent ON transactions (payment_intent_id)
  WHERE payment_intent_id IS NOT NULL;
CREATE INDEX ix_transactions_occurred ON transactions (occurred_at);

CREATE TABLE ledger_entries (
  id                TEXT NOT NULL PRIMARY KEY,
  transaction_id    TEXT NOT NULL REFERENCES transactions(id) DEFERRABLE INITIALLY DEFERRED,
  ledger_account_id TEXT NOT NULL REFERENCES ledger_accounts(id),
  amount_minor      INTEGER NOT NULL CHECK (amount_minor <> 0),
  currency          TEXT NOT NULL,
  line              TEXT NOT NULL DEFAULT 'PRINCIPAL' CHECK (line IN ('PRINCIPAL','FEE'))
) STRICT;

CREATE INDEX ix_entries_account ON ledger_entries (ledger_account_id, currency);
CREATE INDEX ix_entries_transaction ON ledger_entries (transaction_id);
```

### 3.3 How the database enforces the rules

Entries are written first and the transaction row last, inside one database transaction. Inserting the transaction row **seals** it: the trigger checks that it balances, and no entry can be added afterwards. So the rules hold even if application code has a bug.

```sql
-- A transaction needs at least two entries that sum to zero per currency.
CREATE TRIGGER transactions_must_balance AFTER INSERT ON transactions
WHEN (SELECT COUNT(*) FROM ledger_entries WHERE transaction_id = NEW.id) < 2
  OR EXISTS (SELECT 1 FROM ledger_entries WHERE transaction_id = NEW.id
             GROUP BY currency HAVING SUM(amount_minor) <> 0)
BEGIN
  SELECT RAISE(ABORT, 'transaction does not balance');
END;

-- A posted transaction can't gain entries.
CREATE TRIGGER entries_sealed BEFORE INSERT ON ledger_entries
WHEN EXISTS (SELECT 1 FROM transactions WHERE id = NEW.transaction_id)
BEGIN
  SELECT RAISE(ABORT, 'transaction is sealed');
END;

-- A tracked account only takes entries in its own currency.
CREATE TRIGGER entries_match_account_currency BEFORE INSERT ON ledger_entries
WHEN (SELECT currency FROM ledger_accounts WHERE id = NEW.ledger_account_id) IS NOT NULL
 AND (SELECT currency FROM ledger_accounts WHERE id = NEW.ledger_account_id) <> NEW.currency
BEGIN
  SELECT RAISE(ABORT, 'entry currency does not match account');
END;

-- Amounts are permanent.
CREATE TRIGGER entries_amount_fixed BEFORE UPDATE OF id, transaction_id, amount_minor, currency, line
ON ledger_entries
BEGIN
  SELECT RAISE(ABORT, 'entries are permanent');
END;

-- The only allowed entry change is re-categorizing: moving between two
-- internal accounts of the same kind.
CREATE TRIGGER entries_recategorize_only BEFORE UPDATE OF ledger_account_id ON ledger_entries
WHEN (SELECT kind FROM ledger_accounts WHERE id = OLD.ledger_account_id) NOT IN ('INCOME','EXPENSE')
  OR (SELECT kind FROM ledger_accounts WHERE id = NEW.ledger_account_id)
     IS NOT (SELECT kind FROM ledger_accounts WHERE id = OLD.ledger_account_id)
BEGIN
  SELECT RAISE(ABORT, 'only a category can change');
END;

CREATE TRIGGER entries_no_delete BEFORE DELETE ON ledger_entries
BEGIN
  SELECT RAISE(ABORT, 'entries are permanent');
END;

CREATE TRIGGER transactions_no_delete BEFORE DELETE ON transactions
BEGIN
  SELECT RAISE(ABORT, 'transactions are permanent');
END;

CREATE TRIGGER transactions_identity_fixed
BEFORE UPDATE OF id, type, payment_intent_id, reverses_transaction_id, idempotency_key ON transactions
BEGIN
  SELECT RAISE(ABORT, 'a transaction''s identity is permanent');
END;
```

The rule that reversals can't exceed the original amount spans several transactions, so the posting service enforces it instead, with tests.

### 3.4 Posting examples

Amounts are signed. Internal accounts are in italics.

| Event | Transaction type | Entries |
|---|---|---|
| Opening balance of RWF 200,000 on a wallet | `OPENING_BALANCE` | Wallet +200,000; *Opening balances* −200,000 |
| Income of RWF 100,000 into a wallet | `INCOME` | Wallet +100,000; *Salary* −100,000 |
| Expense of RWF 25,000 from a bank account | `EXPENSE` | Bank −25,000; *Groceries* +25,000 |
| Payment of RWF 50,000 to a beneficiary | `PAYMENT` | Wallet −50,000; *Rent* +50,000 |
| The same payment with a known RWF 250 fee | `PAYMENT` | Wallet −50,000; *Rent* +50,000; Wallet −250 (`FEE`); *Fees* +250 (`FEE`) |
| Transfer of RWF 50,000, bank to wallet | `TRANSFER` | Bank −50,000; Wallet +50,000 |
| Transfer of USD 100 to a wallet that received RWF 145,000 | `TRANSFER` | USD bank −100.00; *Currency exchange* +100.00 USD; *Currency exchange* −145,000 RWF; Wallet +145,000; plus a conversion row: USD 100.00 → RWF 145,000 at 1,450 (`ACTUAL`) |
| The same transfer with a USD 1.50 fee | `TRANSFER` | As above, plus USD bank −1.50 (`FEE`); *Fees* +1.50 USD (`FEE`) |
| A USD 20 purchase charged RWF 29,000 to a wallet | `PAYMENT` | Wallet −29,000; *Shopping* +29,000; plus a conversion row: USD 20.00 → RWF 29,000 at 1,450 |
| Balance adjustment of −RWF 3,000 | `ADJUSTMENT` | Wallet −3,000; *Balance adjustments* +3,000 |
| Refund of RWF 20,000 from a merchant | `REFUND` | Wallet +20,000; *Groceries* −20,000 |
| Reversal of the RWF 25,000 expense | `REVERSAL` | Bank +25,000; *Groceries* −25,000 |

**Corrections and fees**

- **Reversals and refunds** are new transactions linked to the original, and both stay visible. Partial amounts are allowed, up to what remains unreversed.
- **A fee known in advance** comes from the rail, such as the provider's published prices on a USSD profile. It's saved on the payment when it's confirmed and posts with it, so changing the prices later never rewrites an earlier payment. If the rail can't say, the fee stays unknown rather than zero.
- **A fee learned after posting** becomes a separate `FEE` transaction with `related_transaction_id` set, because posted transactions are sealed.
- **Changing a category** moves the internal entry and writes to `audit_log`. Tracked balances don't change.
- **Changing a description, note, or date** updates the transaction and writes to `audit_log`.

### 3.5 Currencies and exchange rates

tunga supports RWF, USD, EUR, GBP and KES, listed with their decimal places in `supportedCurrencies`; adding a code there is all a new ISO 4217 currency needs. Amounts are integers in each currency's smallest unit, and a `Money` value never adds two currencies without a rate.

**Conversions** (schema version 7). A transaction that crosses currencies keeps one permanent `transaction_conversions` row: the original amount and currency, the settled amount and currency, the rate as exact decimal text, and where the rate came from: `ACTUAL` (worked out from the two amounts), `MANUAL` (typed by the person) or `REFERENCE`. `rate_base` says which way round the rate is: a typed rate is kept exactly as typed, such as 1,453.27 RWF per USD, and a worked-out rate is stored the way people quote it, at least 1. Rows can't be updated or deleted. The ledger entries themselves are unchanged: each stays in its account's currency, and a transfer between currencies still balances per currency through *Currency exchange*.

```sql
CREATE TABLE transaction_conversions (
  transaction_id        TEXT NOT NULL PRIMARY KEY REFERENCES transactions(id),
  original_amount_minor INTEGER NOT NULL CHECK (original_amount_minor > 0),
  original_currency     TEXT NOT NULL,
  settled_amount_minor  INTEGER NOT NULL CHECK (settled_amount_minor > 0),
  settled_currency      TEXT NOT NULL CHECK (settled_currency <> original_currency),
  rate                  TEXT NOT NULL,
  rate_base             TEXT NOT NULL CHECK (rate_base IN (original_currency, settled_currency)),
  rate_kind             TEXT NOT NULL CHECK (rate_kind IN ('ACTUAL','MANUAL','REFERENCE')),
  created_at            TEXT NOT NULL
) STRICT;
```

**Rates.** Published reference rates are cached in `exchange_rates`: base and quote currency, rate as decimal text, provider, when it applied and when it was fetched. They come from ExchangeRate-API's open endpoint, fetched at most every 12 hours, and only currency codes are sent. Offline, the cached rates are used with their age shown. A rate between two currencies is found directly, the other way round, or through a currency both were published against at the same time.

**Arithmetic.** Rates are exact fractions held in big integers; no floating point is used for money or rates. A conversion rounds to the nearest smallest unit, halves away from zero, so the same conversion always gives the same amount. A rate worked out from two amounts is stored to 10 decimal places; the amounts are what count.

**Reporting.** Net worth is per currency in the ledger. Home converts it to the reporting currency (a setting, RWF by default) with the newest cached rates, shows how old they are, and lists any currency without a rate instead of guessing. Changing the reporting currency never touches the ledger.

**Left out of net worth** (schema version 6). `tracked_accounts.in_net_worth` is 1 unless the person turns *Count in net worth* off for an account, which then stays out of net worth and the total balance while keeping its balance and history.

## 4. Beneficiaries

Identity is separate from destination, so one person can later have several payment routes.

```sql
CREATE TABLE beneficiaries (
  id           TEXT NOT NULL PRIMARY KEY,
  display_name TEXT NOT NULL,
  party_type   TEXT NOT NULL CHECK (party_type IN ('PERSON','BUSINESS')),
  nickname     TEXT,
  note         TEXT,
  archived_at  TEXT,
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL
) STRICT;

CREATE TABLE beneficiary_destinations (
  id             TEXT NOT NULL PRIMARY KEY,
  beneficiary_id TEXT NOT NULL REFERENCES beneficiaries(id),
  kind           TEXT NOT NULL CHECK (kind IN ('PHONE','BANK_ACCOUNT','MERCHANT_CODE')),
  provider       TEXT NOT NULL,
  identifier     TEXT NOT NULL,
  archived_at    TEXT,
  created_at     TEXT NOT NULL,
  updated_at     TEXT NOT NULL
) STRICT;

-- Normalized identifiers make likely duplicates easy to find.
CREATE UNIQUE INDEX ux_active_destination ON beneficiary_destinations (kind, provider, identifier)
  WHERE archived_at IS NULL;
```

**History is copied, not referenced.** Payment intents and transactions store the recipient's name and destination as they were at the time. Editing a beneficiary changes future payments only. Beneficiaries are archived rather than deleted, so a past payment always shows who it went to.

## 5. Payments

### 5.1 Structure

| Table | Holds |
|---|---|
| `funding_sources` | Which tracked accounts can pay, through which provider |
| `payment_intents` | One payment the user confirmed: recipient, source, amount, and current status |
| `payment_attempts` | Each time it was dialled. A retry is a new attempt on the same intent. |
| `payment_status_events` | Append-only history of status changes and the evidence for each |

The payment composer's draft stays in app state. An intent is written when the user confirms, before the USSD handoff, so it survives the app being killed.

```sql
CREATE TABLE funding_sources (
  ledger_account_id TEXT NOT NULL PRIMARY KEY REFERENCES tracked_accounts(ledger_account_id),
  provider          TEXT NOT NULL,
  enabled           INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0,1)),
  updated_at        TEXT NOT NULL
) STRICT;

CREATE TABLE payment_intents (
  id                     TEXT NOT NULL PRIMARY KEY,
  reference              TEXT NOT NULL UNIQUE,
  status                 TEXT NOT NULL CHECK (status IN ('INITIATION_REQUESTED','SUBMITTED',
                           'AWAITING_CONFIRMATION','USER_REPORTED_COMPLETED','CONFIRMED_BY_MESSAGE',
                           'COMPLETED','FAILED','CANCELLED','EXPIRED','REVERSED')),
  provider               TEXT NOT NULL,
  source_account_id      TEXT NOT NULL REFERENCES funding_sources(ledger_account_id),
  beneficiary_id         TEXT REFERENCES beneficiaries(id),
  recipient_name         TEXT,
  destination_kind       TEXT NOT NULL,
  destination_identifier TEXT NOT NULL,
  destination_account_id TEXT REFERENCES tracked_accounts(ledger_account_id),
  amount_minor           INTEGER NOT NULL CHECK (amount_minor > 0),
  currency               TEXT NOT NULL,
  known_fee_minor        INTEGER CHECK (known_fee_minor IS NULL OR known_fee_minor >= 0),
  category_id            TEXT REFERENCES categories(id),
  note                   TEXT,
  client_key             TEXT NOT NULL UNIQUE,
  created_at             TEXT NOT NULL,
  updated_at             TEXT NOT NULL
) STRICT;

CREATE INDEX ix_intents_status ON payment_intents (status);

CREATE TABLE payment_attempts (
  id                 TEXT NOT NULL PRIMARY KEY,
  intent_id          TEXT NOT NULL REFERENCES payment_intents(id),
  attempt_number     INTEGER NOT NULL CHECK (attempt_number >= 1),
  rail               TEXT NOT NULL,
  outcome            TEXT CHECK (outcome IN ('STARTED','ACCEPTED','FAILED','UNKNOWN')),
  provider_reference TEXT,
  details            TEXT,  -- anything else a rail keeps; never a secret
  started_at         TEXT NOT NULL,
  UNIQUE (intent_id, attempt_number)
) STRICT;

CREATE TABLE payment_status_events (
  id                 TEXT NOT NULL PRIMARY KEY,
  intent_id          TEXT NOT NULL REFERENCES payment_intents(id),
  attempt_id         TEXT REFERENCES payment_attempts(id),
  from_status        TEXT,
  to_status          TEXT NOT NULL,
  evidence_kind      TEXT NOT NULL CHECK (evidence_kind IN ('SYSTEM','USER','MESSAGE','PROVIDER')),
  provider_reference TEXT,
  occurred_at        TEXT NOT NULL,
  recorded_at        TEXT NOT NULL
) STRICT;

-- The same provider message can't be counted twice.
CREATE UNIQUE INDEX ux_message_reference ON payment_status_events (provider_reference)
  WHERE evidence_kind = 'MESSAGE' AND provider_reference IS NOT NULL;

CREATE TRIGGER status_events_no_update BEFORE UPDATE ON payment_status_events
BEGIN
  SELECT RAISE(ABORT, 'status events are append-only');
END;

CREATE TRIGGER status_events_no_delete BEFORE DELETE ON payment_status_events
BEGIN
  SELECT RAISE(ABORT, 'status events are append-only');
END;
```

### 5.2 Status changes

| From | To | Trigger | Posts to ledger? |
|---|---|---|---|
| (new) | `INITIATION_REQUESTED` | User confirms the review | No |
| `INITIATION_REQUESTED` | `SUBMITTED` | The rail started it, or the provider accepted it | No |
| `INITIATION_REQUESTED` | `FAILED` | The rail is certain it didn't go | No |
| `INITIATION_REQUESTED` | `AWAITING_CONFIRMATION` | The rail's result is unknown, or the app stopped mid-attempt | No |
| `SUBMITTED` | `AWAITING_CONFIRMATION` | App regains focus or restarts, on a rail that can't report results | No |
| `SUBMITTED` or `AWAITING_CONFIRMATION` | `USER_REPORTED_COMPLETED` | User says it went through | **Yes** |
| `SUBMITTED` or `AWAITING_CONFIRMATION` | `CONFIRMED_BY_MESSAGE` | A provider message matches | **Yes** |
| `SUBMITTED` or `AWAITING_CONFIRMATION` | `COMPLETED` | The provider confirms it | **Yes** |
| `SUBMITTED` or `AWAITING_CONFIRMATION` | `FAILED` or `CANCELLED` | User report, provider, or message | No |
| `AWAITING_CONFIRMATION` or `FAILED` | `INITIATION_REQUESTED` | A retry, which becomes a new attempt | No |
| `FAILED`, `CANCELLED`, or `EXPIRED` | `CONFIRMED_BY_MESSAGE` or `COMPLETED` | Stronger evidence that the money moved | **Yes** |
| `FAILED` or `CANCELLED` | `USER_REPORTED_COMPLETED` | User corrects their answer; refused if the last attempt certainly failed | **Yes** |
| `USER_REPORTED_COMPLETED` | `CONFIRMED_BY_MESSAGE` or `COMPLETED` | Stronger evidence arrives later | Principal stays posted once; updates `evidence`, with a linked fee correction if a message confirms a different fee |
| Any posted status | `REVERSED` | The whole transaction is reversed, from the payment or its receipt, or a message or provider shows it failed | Yes; a linked `REVERSAL` |

A partial reversal or a refund leaves the status as it is, because the payment did happen. Each change writes its status event, updates the intent, and posts any ledger entries in **one database transaction**. An intent can wait in `AWAITING_CONFIRMATION` indefinitely. `EXPIRED` is reserved for future provider integrations.

### 5.3 Payment rules

- **Paying your own account is a transfer.** If the destination matches a tracked account, `destination_account_id` is set and the payment posts as a `TRANSFER`, so it doesn't count as spending.
- **Confirmation preserves historical movements.** An initiated payment can post even if its source or destination was archived while it waited. The accounts stay archived and still reject new manual transactions.
- **Confirmed fees replace estimates through corrections.** If a message arrives after a user report, any fee difference becomes one signed `FEE` transaction linked through `related_transaction_id`. A higher fee debits the source; a lower fee credits it, including a confirmed zero fee. The original entries stay sealed. The correction, confirmed fee, evidence, and status commit atomically, and replay adds nothing. A full reversal or refund also reverses the fee correction. Fee credits reduce spending rather than count as income.
- **Double taps are harmless.** `client_key` is created when the review screen opens, so a repeated tap finds the existing intent. Only one attempt can be in progress at a time.
- **A retry warns first.** The earlier attempt may have succeeded, so the app asks the user to check before dialling again. If both attempts really went through, the second is recorded as its own payment.
- **Message matching can't guess.** A message posts automatically only if its amount, destination, and time window match exactly one waiting intent. Otherwise, the app asks the user. The rules are specified with RAN-031.
- **Raw messages aren't stored.** Only the provider reference and the matched facts are kept, which limits what a stolen device or backup can reveal.

### 5.4 Payment orchestrator

Every payment separates **what to pay** from **how the money moves**. The orchestrator (`lib/payments/payment_orchestrator.dart`) owns the first and is the same for every way of paying. A **rail** owns the second, and adding a way of paying means adding a rail.

| The orchestrator owns | A rail answers |
|---|---|
| Saving the payment before anything is sent | Can you make this payment? |
| Double tap and one-attempt-at-a-time protection | Can you send it, and what happened? |
| Statuses, their history, and retries | Do you know the result yet? (optional) |
| Recovery after the app stops | What does this provider message say? (optional) |
| Posting to the ledger, exactly once | |

Rails never touch the ledger or the database, so a new rail can't break the accounting rules. `RailRegistry` lists the rails in order of preference, and the first that can make a payment is used.

A rail reports one of four results. **Unknown is not failed**, because the money may have moved.

| Result | Meaning | Status | Retry |
|---|---|---|---|
| `STARTED` | It began, and only something later can say how it ended, as with USSD | `SUBMITTED` | Asks the person to check first |
| `ACCEPTED` | The provider took it and gave a reference | `SUBMITTED` | Asks the person to check first |
| `FAILED` | It certainly didn't go | `FAILED` | Allowed |
| `UNKNOWN` | It may have gone, as with a timeout or a crash | `AWAITING_CONFIRMATION` | Asks the person to check first |

Only evidence posts to the ledger: the person's report, a matching message, or the provider's confirmation. Each is labelled by source.

Adding another USSD provider should only need a new provider profile. A provider's API needs a new rail and probably a tunga server, because API keys can't safely live on a phone. A method with its own approval step would add a screen and a status. `funding_sources` allows one provider per account, so it must widen when an account first has two ways of paying.

Tests prove the fit with a fake API-style rail, which runs the whole lifecycle without changing the orchestrator.

### 5.5 References

Every transaction and payment has a short reference that a person can read, such as `RNG-7K3F9Q2M`. It's random, so it doesn't reveal how many transactions someone has, and it leaves out `0`, `O`, `1`, and `I`.

- A payment gets its reference when the person confirms it, and every attempt keeps it. Its transaction takes the same reference when it posts.
- Manual transactions, transfers, opening balances, and adjustments get their own. So do refunds and reversals, which stay linked to the original. A fee shares its payment's.
- The database requires a reference on every transaction and rejects any change to one. Activities search finds them.
- `provider_reference` is the provider's own reference, and is shown only once a provider has given one.

## 6. Reading the data

| Need | How |
|---|---|
| Account balance | `SUM(amount_minor)` of the account's entries, using `ix_entries_account` |
| Net worth | Tracked asset and liability balances per currency, excluding archived accounts. |
| Total balance | Tracked asset balances per currency, excluding archived accounts. Money owed is shown separately under Liabilities. |
| Different currencies | Shown separately. MVP has no exchange rates, so amounts in different currencies aren't added together. |
| Activities | `transactions`, plus intents that aren't posted yet. A posted intent appears only as its transaction, so nothing shows twice. |
| Activities amount | The entries on tracked accounts. Internal entries supply only the category label. |
| Spending by category (post-MVP) | Entries on `EXPENSE` accounts. Transfers, opening balances, and adjustments never touch those accounts, so they are excluded automatically. |
| Balance source label | None on screen: the app says "Balance". All MVP balances are still derived from the ledger, so they aren't verified by a provider. |

Queries run in repositories, never in widget `build()` methods.

## 7. Other tables

```sql
CREATE TABLE audit_log (
  id          TEXT NOT NULL PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id   TEXT NOT NULL,
  field       TEXT NOT NULL,
  old_value   TEXT,
  new_value   TEXT,
  changed_at  TEXT NOT NULL
) STRICT;

CREATE INDEX ix_audit_entity ON audit_log (entity_type, entity_id);

-- Manual planned payments for Home's "Coming up" (RAN-032). Never ledger entries.
CREATE TABLE planned_payments (
  id                    TEXT NOT NULL PRIMARY KEY,
  title                 TEXT NOT NULL,
  amount_minor          INTEGER NOT NULL CHECK (amount_minor > 0),
  currency              TEXT NOT NULL,
  due_on                TEXT NOT NULL,
  beneficiary_id        TEXT REFERENCES beneficiaries(id),
  source_account_id     TEXT REFERENCES tracked_accounts(ledger_account_id),
  status                TEXT NOT NULL CHECK (status IN ('UPCOMING','DONE','CANCELLED')),
  posted_transaction_id TEXT REFERENCES transactions(id),
  created_at            TEXT NOT NULL,
  updated_at            TEXT NOT NULL
) STRICT;

CREATE INDEX ix_planned_due ON planned_payments (status, due_on);
```

**Goals** (schema version 28). `goals` holds what's being saved toward. `goal_allocation_events` holds each reservation, release, move, use and undo, and can't be updated or deleted; what's reserved is their sum. `goal_usage_links` points a use at a payment already posted, at most one current use per payment. Nothing here posts to the ledger. Backing, shortfalls and progress are worked out from recorded balances and never stored. See the [goals plan](./tunga-goals-implementation-plan.md).

**Debt goals** (schema version 30). `goal_loans` links a loan to a debt goal, with what it owed then. That baseline never changes, a loan is in one goal at a time, and removing it keeps the row. `loan_settlement_confirmations` holds the person saying a loan is settled, which can be revoked. Neither changes a loan or posts anything; progress is worked out from the loan's repayments.

Version 28 needs a full release, not a Shorebird patch: a version without it refuses the database, and refuses backups made from it. Older backups restore and upgrade.

**Automatic links** (schema version 29). `planned_auto_links` marks a planned settlement tunga made from a text by itself, and what else it changed (the transaction's category, or counting it on a loan), so unlinking can put that back. The settlement itself is an ordinary `planned_settlements` row, and nothing is posted. It needs a full release, for the same reasons as version 28.

**Bills and subscriptions** (schema version 37). `planned_payments` gains `payment_type` (`BILL` or `SUBSCRIPTION`; null for income and loan installments), `brand_id` (a [brand](./TUNGA-BRANDS.md) id, or null) and `amount_is_estimate`. `planned_schedules` gains `every`, how many weeks, months or years apart, 1 by default. Columns are only added. Existing payments become bills, and a repeating one named for a known subscription becomes a subscription with its brand. It needs a full release, for the same reasons as version 28.

**Left out of MVP:** budgets, goals, loans, households, recurring rules, exchange rates, and sync state. The PRD's `UserProfile` stays in device settings until a feature needs it in the database. Each of these can be added later with a migration and without changing the ledger.

## 8. Required tests

| Rule | Test |
|---|---|
| Balancing | Unbalanced and single-entry transactions are rejected |
| Sealing | Adding an entry to a posted transaction is rejected |
| Permanence | Changing an amount or deleting an entry or transaction is rejected |
| Categories | Re-categorizing works, and tracked balances don't change |
| Category limits | Moving an entry to a tracked account or a different kind is rejected |
| Currency | A tracked account rejects other currencies, and a cross-currency transfer balances per currency |
| Single posting | A user report followed by a matching message posts once and upgrades the evidence |
| Replay | The same provider message or idempotency key can't apply twice |
| Unresolved payments | Waiting, failed, and cancelled intents don't change any balance |
| Reversals | Partial reversals work, and exceeding the original amount is rejected |
| Own accounts | A payment to a tracked account posts as a transfer |
| Archiving | An archived account leaves net worth, and its balance and history stay intact |
| Recovery | An app restart at each payment status resumes correctly |
| Reconciliation | All entries sum to zero per currency, and totals match after a restart |

## 9. What came from studying Menya

Menya was read as a reference. No code or schema is shared.

| Kept as an idea | Why |
|---|---|
| `STRICT` tables and integer money | Bad types and rounding errors can't reach a balance |
| A retry is another attempt at one payment | Dialling again shouldn't create a second record |
| Failed and cancelled are separate | They mean different things to the user |
| Reversals are new movements | The original stays true, and partial amounts work |
| Recipient details copied as facts | Tidying up a beneficiary can't damage history |

| Done differently | Why |
|---|---|
| Double-entry instead of a stored direction | The database can prove that every transaction balances |
| Opening balance as ledger entries, not an account column | Balances have one formula with no special case |
| No status or soft delete on transactions | Unposted payments can't leak into a balance through a missed filter |
| Money in each currency's own smallest unit | RWF has no decimals, and MVP has no rate arithmetic needing extra precision |
| Sync fields left out until sync is designed | Sync is optional and later. UUIDs and `updated_at` keep that path open. |

## 10. Decisions

| ID | Question | Decision |
|---|---|---|
| DM-1 | Non-RWF accounts in MVP | Allowed. Transfers between currencies ask for both amounts, and there are no exchange rates. |
| DM-2 | Date on a user-reported payment | The time of the last USSD handoff, editable by the user |
| DM-3 | Permanently erasing a beneficiary | Archive only in MVP. A privacy-driven erase is decided with the data protection review. |
| DM-4 | Archiving an account with a balance | Allowed, with a warning that the balance will leave net worth. Its entries and history stay, and unarchiving restores it. |
| DM-6 | Account types | Current bank, savings bank, cash, mobile money wallet, credit card, prepaid card, investment, and other. Only a credit card is a liability. |
| DM-7 | Favorite account | One active account holding money. It is the featured card on the Accounts screen, or the first account when none is chosen. A unique index allows only one. |
| DM-8 | Beneficiary destinations in MVP | One per beneficiary in the app: a Rwandan mobile number or a merchant code. Numbers are stored as `2507XXXXXXXX`. Bank accounts wait until tunga can pay them. A merchant code is digits of any length. MTN numbers start 078 or 079, and Airtel numbers 072 or 073. A number that doesn't match its provider's prefix asks for confirmation rather than being refused. |
| DM-9 | Payment orchestrator | One lifecycle with swappable rails, starting with USSD. See section 5.4. |
| DM-10 | References | Every transaction and payment has a permanent short reference, including manual ones. See section 5.5. |
| DM-11 | MTN MoMo USSD | To an MTN number: `*182*1*1*{number}*{amount}#`. To Airtel or other institutions: `*182*1*2*{number}*{amount}#`. The menu is chosen by the number's prefix. The USSD session then asks for the PIN, so tunga never sees it. The code is dialled directly, so the person only sees the PIN prompt. This needs the Phone permission, which Android asks for on the first payment. Merchant codes and bank destinations wait for their menu paths. |
| DM-5 | Database encryption | SQLCipher from the first release, with the key in Android Keystore, because adding it later needs a data migration |
