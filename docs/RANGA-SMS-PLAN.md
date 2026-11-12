# Ranga SMS Reading Plan

Ranga reads provider texts from the phone's SMS inbox instead of only from notifications. That lets it import past transactions, rebuild balances from them, and suggest the person's MoMo and Bank of Kigali accounts.

Notification reading stays as the fallback for anyone who doesn't allow SMS access, and for builds where Google Play refuses the permission.

## Tracker

| Phase | What | Status |
|---|---|---|
| 0 | Decisions and groundwork | In progress |
| 1 | Read SMS directly (new texts) | Not started |
| 2 | Import past texts | Not started |
| 3 | Check texts against the balance chain | Not started |
| 4 | Suggest accounts | Not started |
| 5 | Policy, Play review and release | Not started |

Statuses: Not started, In progress, Done, Blocked. Tick tasks as they land; note the commit or release beside the ones that need it.

## Decisions

| Decision | Why | Status |
|---|---|---|
| Read the inbox with `READ_SMS` only. Catch up on open and on return, and watch the inbox while Ranga is open. No `RECEIVE_SMS` receiver. | The fewest restricted permissions to justify to Google. Coming back from the provider's USSD menu is a return, so payments still confirm. | Proposed |
| Keep notification reading as the fallback. | People who refuse SMS access, and a Play refusal, still work. | Agreed |
| Accounts are only ever suggested; the person confirms each one. | A faked text mustn't be able to add an account. | Agreed |
| Nothing from SMS leaves the phone. | Play's money management rules, and the privacy policy. | Agreed |
| Real texts are only read on the phone, never copied into the project. Tests use made-up texts in the providers' formats. | Privacy. | Agreed |

## Phase 0 — Decisions and groundwork

- [ ] Agree the `READ_SMS`-only approach above.
- [ ] Check on the phone how sender IDs appear in the inbox's `address` column (expected `M-Money`, `MoMo`, `BKeBANK`, `BK BANK`), including on the second SIM.
- [ ] Check how far back the phone keeps MoMo and BK texts.
- [ ] List the MoMo and BK message formats seen in the inbox, including older wording, and which ones Ranga's parsers don't read yet. Only counts and wording patterns, no real values.

## Phase 1 — Read SMS directly

Goal: new provider texts are read from the inbox, with or without notifications, and nothing is counted twice.

Android:
- [ ] Add `READ_SMS` to the manifest.
- [ ] Ask for it with Android's permission dialog, through a channel method; report granted, denied, or "don't ask again".
- [ ] Read the inbox for the chosen sender IDs only, newer than a given point. Return each text's ID, sender, body, time and SIM.
- [ ] Apply the same sender and wording filters as `MessageSenders.kt`, so nothing else reaches Dart.
- [ ] Watch the inbox while Ranga is open (content observer) and pass new matching texts on.
- [ ] Unit tests for the filters.

Dart:
- [ ] An SMS message source beside the notification one.
- [ ] Remember the last text read (its ID and time) so each catch-up starts where the last one stopped.
- [ ] `MessageWatcher` reads from SMS when access is allowed, and from notifications otherwise.
- [ ] A text seen both ways counts once. The provider's reference already prevents a second record; add a test for it.
- [ ] MoMo service notices come from the inbox too.
- [ ] Tests for the catch-up point, switching sources, and duplicates.

Screens:
- [ ] Onboarding step 1 becomes "Allow SMS access", using Android's dialog. Explain first, in Ranga's terse style, what's read and that it stays on the phone. Google requires this disclosure.
- [ ] Profile → Read Messages shows SMS access and lets the person allow it. Notification access stays as the alternative.
- [ ] If SMS access is denied, fall back to the notification flow without fuss.

Done when:
- [ ] On the phone, a MoMo payment made through Ranga is confirmed from the inbox, with notifications for the SMS app turned off.
- [ ] A text that arrived while Ranga was closed is picked up on the next open.
- [ ] Turning SMS access off falls back to notifications.

## Phase 2 — Import past texts

Goal: the person chooses a period, and Ranga records those texts so balances match the latest text.

- [ ] Read balances from texts: MoMo's "Balance: …" and BK's "Available Balance: …".
- [ ] Choose a period: 3, 6 or 12 months.
- [ ] Record texts oldest first, through the existing capture rules.
- [ ] For a new account, work out the starting balance from the oldest imported text, so the account ends on the latest text's balance.
- [ ] For an existing account, import only texts newer than when it was added, unless the person chooses to rebuild it.
- [ ] Show progress, and let it run without freezing the screen.
- [ ] Texts Ranga can't read are counted and skipped, never guessed.
- [ ] Tests: ordering, starting balance, existing accounts, duplicates, unreadable texts.

Done when:
- [ ] On the phone, importing 3 months gives balances that match the latest MoMo and BK texts.

## Phase 3 — Check texts against the balance chain

Goal: fewer "Is this yours?" prompts, and better protection against faked texts.

- [ ] Each text's balance should equal the previous balance, plus or minus the amount and fee.
- [ ] Texts that fit the chain aren't flagged for review.
- [ ] Texts that break it, or have no balance, are flagged as today.
- [ ] Tests, including a faked text in the middle of a real chain.

## Phase 4 — Suggest accounts

Goal: after the import, Ranga offers the accounts it found, and the person confirms them.

- [ ] Group texts by account: MoMo by SIM; BK by the last 4 digits in "your account ****1234".
- [ ] Don't suggest an account that already exists; match it by provider and last digits instead.
- [ ] Only suggest an account backed by several texts that follow the balance chain, or by a recent text. Otherwise show it as "check this".
- [ ] "Accounts found" screen: logo, editable name, balance with "as of" date, a tick box each, and Add.
- [ ] Create each ticked account with its history, using Phase 2's starting balance.
- [ ] Two MoMo wallets on two SIMs: let capture match a text to the right wallet by SIM. Today it assumes one MoMo account.
- [ ] Add "Accounts found" to onboarding after SMS access.
- [ ] Later: offer "New account found" when an alert comes from a BK account Ranga doesn't know.
- [ ] Tests: grouping, existing accounts, two SIMs, a single faked text.

## Phase 5 — Policy, Play review and release

- [ ] Update the privacy policy at corecrest.tech/ranga/privacy-policy: SMS access instead of notification access, history import, account suggestions, all on the phone.
- [ ] Update the Play data safety form.
- [ ] Play permissions declaration: core use "SMS-based money management", review instructions, and a video of the feature. Review can take several weeks.
- [ ] Update the README and About.
- [ ] Release as a full release (new native code and permission), not a Shorebird patch.
- [ ] If Play refuses: ship the Play build without `READ_SMS`, on notifications only. The GitHub APK can keep SMS reading.

## Risks

- Google can refuse the exception if it decides notifications are enough. Our case: only the inbox gives history.
- Texts the person deleted can't be imported, and old wording may not parse.
- Some phones, such as Xiaomi's, need a separate "Service SMS" permission.
- A starting balance worked out from old texts can be off if a text is missing. Show the "as of" balance and keep balance adjustments available.

## Device checks

Run these on the phone with the debug build, beside the release:

- [ ] Allow SMS access in onboarding; deny it; deny with "don't ask again".
- [ ] MoMo payment confirmed with SMS app notifications off.
- [ ] Text received while Ranga is closed, picked up on open.
- [ ] Import 3 months; balances match the latest texts.
- [ ] Suggested accounts: MoMo, and each BK account.
- [ ] Second SIM.
