# tunga SMS Reading Plan

tunga reads provider texts from the phone's SMS inbox instead of only from notifications. That lets it import past transactions, rebuild balances from them, and suggest the person's MoMo and Bank of Kigali accounts.

Notification reading stays as the fallback for anyone who doesn't allow SMS access, and for builds where Google Play refuses the permission.

## Tracker

| Phase | What | Status |
|---|---|---|
| 0 | Decisions and groundwork | Done |
| 1 | Read SMS directly (new texts) | Built; phone checks left |
| 1b | Read more formats | Done |
| 2 | Import past texts | Done |
| 3 | Check texts against the balance chain | Done |
| 4 | Suggest accounts | In progress: built for one MoMo wallet and BK accounts; two SIMs left |
| 5 | Policy, Play review and release | Not started |

Statuses: Not started, In progress, Done, Blocked. Tick tasks as they land; note the commit or release beside the ones that need it.

## Decisions

| Decision | Why | Status |
|---|---|---|
| Use `READ_SMS` and `RECEIVE_SMS`. `READ_SMS` reads the inbox: history, and catching up on open and on return. `RECEIVE_SMS` hears each new text the moment it arrives, even while tunga is closed. | New texts are handled at once rather than on the next open, and a text arriving while tunga is closed is never missed. Both are covered by Play's money management exception. | Agreed |
| Keep notification reading as the fallback. | People who refuse SMS access, and a Play refusal, still work. | Agreed |
| Accounts are only ever suggested; the person confirms each one. | A faked text mustn't be able to add an account. | Agreed |
| Nothing from SMS leaves the phone. | Play's money management rules, and the privacy policy. | Agreed |
| History import reads the last 6 months of texts. | Enough to rebuild recent balances and spending without a long first import. | Agreed |
| For cards, read `BKCardalert` only, never `BK Cards`. | Your call. | Agreed |
| For Bank of Kigali, `BKeBank` and `BK Bank` count as `BKeBANK` and `BK BANK`. | Older BK texts use these spellings. Notification reading already ignores case; the inbox query and receiver must too. | Agreed |
| Real texts are only read on the phone, never copied into the project. Tests use made-up texts in the providers' formats. | Privacy. | Agreed |

## Phase 0 — Decisions and groundwork

- [x] Agree the permissions: `READ_SMS` and `RECEIVE_SMS`.
- [x] Check on the phone how sender IDs appear in the inbox's `address` column, including on the second SIM. (12 Nov 2026)
- [x] Check how far back the phone keeps MoMo and BK texts. (12 Nov 2026)
- [x] List the MoMo and BK message formats seen in the inbox, and which ones tunga's parsers don't read yet. (12 Nov 2026; see Formats below.)

### Findings (12 Nov 2026, test phone)

Read over USB, senders and dates only, no message text.

- The `address` column holds the sender ID exactly as tunga expects: `M-Money`, `MoMo`, `BKeBANK`, `BK BANK`. Older texts also use `BKeBank`, `BK Bank` and `MOMO`; tunga's sender match ignores case, so these already match.
- Texts go back to November 2022, so 6 months of history is there.
- In the last 6 months: `M-Money` 871, `BKeBANK` 573, `BK BANK` 90, `MoMo` 22. The whole inbox has about 14,700 texts, so reading is filtered by sender in the query, not in tunga.
- SIM: current texts carry a SIM number (`2`, and `3` for a few). Texts from before September 2025 carry `-1`, no SIM, likely restored from an older phone. Grouping by SIM (Phase 4) must treat `-1` as unknown, not as another wallet. The 6-month window only holds texts with a SIM number.
- Other provider senders not read today: `BKCardalert` (135 in 6 months) and `BK Cards` (114), likely card alerts; also `MTNMoney`, `MobileMoney`, `BankToMoMo`, `BK`, `MTN`. See Open items.

### Formats (12 Nov 2026, last 6 months)

Counted over USB with tunga's own parsers. Only counts and the first words were shown, with numbers and names hidden.

| Sender | Read | Passed the filter, not read | Filtered out |
|---|---|---|---|
| `M-Money` | 821 | 28 | 22 |
| `BKeBANK` | 142 | 0 | 431 |
| `BK BANK` | 64 | 22 | 4 |
| `MoMo` (notices) | 22 | – | – |
| `BKCardalert` | not read yet: 135 | | |

Not read yet, by opening words:

- `M-Money`: "TransactionId: … Your payment of …" (14), "*164*TxId:…*S*Your payment of … RWF" (about 10), and a "You have received … RWF" variant (3).
- `M-Money` filtered out: loan texts ("Your loan application of …", "Your loan BKLOAN…") and a few "Dear …" texts. Probably not transactions; check.
- `BKeBANK` filtered out: one-time passcodes (about 294, correctly dropped), "TRANSFER - MTN mobile money" (45, bank to MoMo), "Bank of Kigali Alert Notification" (25), "TRANSFER - Bank of Kigali" (21, bank to bank), "Bill payment - Credit card" (11), "Bill payment - Cash Power" (7), "Alert Notification - Account Credited" (4), "BK Pay Beneficiary" (2), and loan texts.
- `BK BANK`: "Dear …" alerts with other wording than the debit/credit one tunga reads (22).
- `BKCardalert`: "<cardholder>,<currency><amount> Purchase approved/declined/reversed with **1234", "Mail/phone Order approved/declined", and RWF "payment for **1234".

## Phase 1 — Read SMS directly

Goal: new provider texts are read from the inbox, with or without notifications, and nothing is counted twice.

Android:
- [x] Add `READ_SMS` and `RECEIVE_SMS` to the manifest.
- [x] Ask for both with Android's permission dialog, through a channel method; report granted, denied, or "don't ask again".
- [x] Read the inbox for the chosen sender IDs only, newer than a given point, matching sender IDs regardless of case (the inbox query compares case-sensitively by default, so it must ask not to). Return each text's sender, body and time. (The SIM is left for Phase 4.)
- [x] Apply the same sender and wording filters as `MessageSenders.kt`, so nothing else reaches Dart.
- [x] An SMS receiver (`SMS_RECEIVED`) that keeps only the chosen senders' texts, joining a text's parts first.
- [x] While tunga is open, the receiver passes each new text to Dart at once.
- [x] While tunga is closed, the receiver keeps the text in an encrypted backlog (as MoMo notices are kept today) until Dart has recorded it; the inbox catch-up on open covers anything the backlog misses.
- [x] The receiver does no parsing and no network work, and stays well within Android's time limit for receivers.
- [x] Unit tests for the filters, including `BKeBank` and `BK Bank`.

Dart:
- [x] An SMS message source beside the notification one.
- [x] Remember the last text read (by time, on the Android side, moved on only once Dart has recorded it) so each catch-up starts where the last one stopped.
- [x] `MessageWatcher` reads from SMS when access is allowed, and from notifications too where that's allowed; recording is idempotent.
- [x] A text seen both ways counts once. The provider's reference already prevents a second record; add a test for it.
- [x] MoMo service notices come from the inbox too.
- [x] A text heard by the receiver and found again by the catch-up counts once.
- [x] Tests for the catch-up point, switching sources, and duplicates.

Screens:
- [x] Onboarding step 1 asks for SMS access with Android's dialog (the button still says "Allow message access"). Explain first, in tunga's terse style, what's read and that it stays on the phone. Google requires this disclosure.
- [x] Profile → Read Messages shows SMS access and lets the person allow it. Notification access stays as the alternative.
- [x] If SMS access is denied, fall back to the notification flow without fuss.

Done when:
- [x] On the phone, a MoMo payment made through tunga is confirmed from the inbox, with notification access off. (12 Nov 2026; the waiting screen then needed a fix, ad44fe0.)
- [x] A text that arrived while tunga was closed is recorded on the next open, from the receiver's backlog. (12 Nov 2026)
- [x] A text that arrives while tunga is open shows up straight away, without leaving and coming back. (12 Nov 2026)
- [ ] Turning SMS access off falls back to notifications.

## Phase 1b — Read more formats

Goal: every provider text that's a transaction is read, before history import depends on them. Done 12 Nov 2026: the person allowed reading the unread texts on the phone; none of their content is in the project, and the tests use made-up texts.

- [x] `M-Money` "TransactionId: … Your payment of …" to a person, with no bank named.
- [x] `M-Money` "*162*TxId:…Your payment of … to <payee> with token…": bills paid through MoMo's menu. Water and electricity (WASAC, EUCL, REG, Cash Power) go to Utilities.
- [x] `M-Money` "You have received … on your mobile money account … Financial Transaction Id".
- [x] `M-Money` loan repayments ("… RWF has been used to pay your loan", "Your repayment of …", "Repayment of … initiated by …"). One repayment brings two texts with the same reference; it counts once.
- [x] `M-Money` cash taken out at an agent ("You have via agent: …"). It goes to the person's cash account when they have exactly one.
- [x] `BKeBANK` "TRANSFER - MTN mobile money" (bank to MoMo). A transfer when the wallet is the person's own.
- [x] `BKeBANK` "TRANSFER - Bank of Kigali", "TRANSFER - <other bank>" and "TRANSFER" with no dash (such as to a virtual card). A transfer when the other account is the person's own, in the same currency.
- [x] `BKeBANK` "Bank of Kigali Alert Notification" and "Alert Notification - Account Credited". They give the day only, so they're placed at noon; the reference matches the transfer text, so the two count once.
- [x] `BKeBANK` "Bill payment - …" (credit card, Cash Power), with what it was for; a charge of "RWF null" counts as none. Paying the person's own card is a transfer to it.
- [x] `BKeBANK` "BK Pay Beneficiary: …" payments to businesses, with dates such as "Thu Sep 03 14:00:36 CAT 2026".
- [x] Dollars: `BK BANK`, `BKeBANK` transfers and alert notifications in USD, written "USD 300" or "15.0USD", kept in cents. They update a USD account with the same last 4 digits; a dollar text never touches a franc account.
- [x] Transfers between a dollar and a franc account: recorded as one transfer between currencies, each account in its own currency. When the message gives one side, the other is worked out from the latest published rate and marked as an estimate; the other account's own message then puts it right with a linked "Exchange rate correction", matched by reference or by time (within 10 minutes). With no rate yet, only the side in the message is recorded.
- [x] Loans: money that moves is recorded (a loan paid into MoMo as money received, each repayment as a payment). Loan approvals, closures and "repayment was successful" notices aren't money moving, so they're left out. (Proposed; change if needed.)
- [x] Re-run the count. In the last 6 months, every text that moves money is read. What's left: loan approvals and closures, promotions, notices, a failed payment, a pending transfer, and a card-expiry reminder.

## Phase 2 — Import past texts

Goal: tunga records the last 6 months of texts so balances match the latest text.

- [x] Read balances from texts: MoMo's "Balance: …", "Your new balance: …", BK's "Available Balance: …" and "A/c Balance: …", in francs or dollars.
- [x] Import the last 6 months of texts. No period to choose.
- [x] Record texts oldest first, through the same rules as a text that just arrived.
- [x] An account the texts are about starts from its oldest text with a balance: the balance just before it becomes the account's balance then, so the account ends on the latest text's balance. Its history start moves back; the balance typed when it was added stays, moved to that start, with an adjustment "Balance worked out from texts" for the difference. (Decided 12 Nov 2026: existing accounts are rebuilt from their texts.) An account with no text keeps its typed balance.
- [x] Importing again records only what's new and doesn't move the start again.
- [x] Texts are put in the order the money moved, not the order they arrived.
- [x] Money moved without a text: when two texts in a row give a balance tunga doesn't have, the difference is recorded as "Not in your texts" where it first showed, so the balance follows the provider's and ends on the latest text. (On the test phone's 6 months: MoMo and BK both end exactly on their latest texts, with 31 such adjustments.)
- [x] One movement texted by two senders (such as BK BANK and BKeBANK) counts once, fee included; two movements of the same amount texted the same way count twice.
- [x] Runs once by itself after SMS access is allowed, and again from Profile → Read Messages → "Import past texts". (Decided 12 Nov 2026.)
- [x] Show progress, and let it run without freezing the screen. Screens refresh once at the end rather than for each text.
- [x] Texts tunga can't read are counted and skipped, never guessed.
- [x] Tests: ordering, starting balance, existing accounts, duplicates, running once.

Done when:
- [x] On the phone, importing 6 months gives balances that match the latest MoMo and BK texts.

## Phase 3 — Check texts against the balance chain

Goal: fewer "Is this yours?" prompts, and better protection against faked texts.

- [x] Each text's balance should equal the previous balance, plus or minus the amount and fee. A text with no balance carries the chain on.
- [x] During an import, texts that fit the chain aren't flagged for review.
- [x] Texts that break it, or can't be followed, are flagged as today.
- [x] Texts that arrive one at a time: keep each account's last texted balance, so new texts are checked too (schema v15 `text_balances`).
- [x] Tests, including a text in the middle of a real chain whose balance doesn't follow.

## Phase 4 — Suggest accounts

Goal: after the import, tunga offers the accounts it found, and the person confirms them.

- [x] Group texts by account: BK by the last 4 digits of its number; MoMo as one wallet for now (by SIM is below).
- [x] Don't suggest an account that already exists; match it by provider and last digits instead. One turned down isn't offered again (schema v16 `skipped_found_accounts`).
- [x] An account whose texts follow the balance chain at least twice starts ticked. Any other is shown unticked as "Check this", however recent, so a single faked text is never ticked for the person.
- [x] "Accounts found" screen: logo, editable name, balance with "as of" date, a tick box each, and Add. Accounts shows a banner while any are found.
- [x] Create each ticked account with its history, using Phase 2's starting balance. The import waits until there's an account for the texts to go to.
- [x] The MoMo number: BK's transfer text gives the wallet's phone number, and an MTN text of the same amount, the other way, within 5 minutes shows it's the person's own. Found wallets get its last 4 digits; a wallet tracked without a number is offered it (ticked once two transfers agree).
- [ ] Two MoMo wallets on two SIMs: let capture match a text to the right wallet by SIM. Today it assumes one MoMo account.
- [x] Add "Accounts found" to onboarding after SMS access.
- [x] Offer a new account as its texts come: each text about an account tunga doesn't track is noted (schema v17 `account_alerts`), and Notifications shows it under "New accounts", counted on the bell, until it's added or turned down. In-app only; tunga posts no phone notifications.
- [x] Tests: grouping, existing accounts, a single faked text, turned down, onboarding, Accounts. Two SIMs left.

## Phase 5 — Policy, Play review and release

- [ ] Update the privacy policy at corecrest.tech/tunga/privacy-policy: SMS access instead of notification access, history import, account suggestions, all on the phone.
- [ ] Update the Play data safety form.
- [ ] Play permissions declaration for `READ_SMS` and `RECEIVE_SMS`: core use "SMS-based money management", review instructions, and a video of the feature. Review can take several weeks.
- [x] Update the README and About.
- [ ] Release as a full release (new native code and permission), not a Shorebird patch.
- [ ] If Play refuses: ship the Play build without the SMS permissions, on notifications only. The GitHub APK can keep SMS reading.

## Open items

- BK card alerts: read `BKCardalert` only, never `BK Cards` (decided 12 Nov 2026). Purchases are read (13 Nov 2026): recorded on a tracked card by its last 4 digits; paid in another currency, the card's amount is how far "Avail Bal" fell since its last text, or else the published rate. Left: other formats (top-ups or repayments, ATM, declines, refunds) from the phone, and offering cards as found accounts.
- `MTNMoney`, `MobileMoney` and `BankToMoMo` send a few texts. Check whether any are transactions tunga should read.

## Risks

- Google can refuse the exception if it decides notifications are enough. Our case: only the inbox gives history.
- Texts the person deleted can't be imported, and old wording may not parse.
- Some phones, such as Xiaomi's, need a separate "Service SMS" permission.
- A starting balance worked out from old texts can be off if a text is missing. Show the "as of" balance and keep balance adjustments available.

## Device checks

Run these on the phone with the debug build, beside the release:

- [ ] Allow SMS access in onboarding; deny it; deny with "don't ask again".
- [ ] MoMo payment confirmed with SMS app notifications off.
- [ ] Text received while tunga is closed, recorded on open.
- [ ] Text received while tunga is open, shown straight away.
- [ ] Phone restarted with an unrecorded text waiting.
- [x] Import 6 months; balances match the latest texts.
- [x] A new MoMo or BK text after the import isn't left to confirm.
- [ ] Suggested accounts: MoMo, and each BK account.
- [ ] Second SIM.
