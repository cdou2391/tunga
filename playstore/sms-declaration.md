# SMS permissions declaration

For the Permissions Declaration Form in Play Console: App content → Sensitive permissions → SMS and Call Log.

## Permissions declared

- `READ_SMS`
- `RECEIVE_SMS`

## Core functionality

**Pick:** "SMS-based money management" if the form lists it. Otherwise pick "SMS-based financial transactions", the closest current option, and describe the use as below.

## Describe how your app uses the permissions

tunga is a personal finance app for Rwanda. Mobile money and bank activity there is confirmed to the account holder by SMS: MTN Mobile Money and Bank of Kigali send a text for every payment, transfer, fee and balance change. These texts are the only record people get. tunga reads them to record each transaction in the user's own encrypted ledger on the phone, and to keep account balances right.

- **RECEIVE_SMS** records a transaction as soon as its confirmation text arrives. It also confirms payments the user starts in tunga through MoMo USSD, so a payment is marked as completed only once MTN's text says so.
- **READ_SMS** reads existing payment texts from the chosen senders once, when the user sets tunga up, so their accounts start with their real history and balances. It also catches texts that arrived while tunga was closed.

How tunga limits what it reads:
- The user chooses which payment senders tunga reads, from a fixed list of exact sender IDs (M-Money, MoMo, BKeBANK, BK BANK, BKCardalert). tunga never reads texts from any other sender.
- From the payment senders (M-Money, BKeBANK, BK BANK, BKCardalert), only texts in a known transaction format are read; others are ignored and never stored. Texts from MTN's MoMo sender that aren't transactions, such as service and loan notices, are kept with their wording on the phone, so the user can read them in tunga next to their transactions.
- Everything stays on the device, in an encrypted database. No SMS content or derived data is sent to any server, shared or sold. tunga has no account, analytics or ads.
- The user can turn this off at any time, in onboarding ("Not now") or in Profile. tunga then works with transactions entered by hand.

## Why there's no alternative

- **Notifications aren't reliable or complete.** tunga also offers notification access as another source. But a notification is gone once dismissed, isn't shown while the phone is off or the app is closed, and some phones and messaging apps don't post one. So transactions and balances would be missed.
- **No API exists.** Neither MTN Mobile Money nor Rwandan banks offer a personal API that a third-party app can use to read a user's own transactions.
- **SMS Retriever and the SMS User Consent API don't fit.** They read one verification code that the app requested, not ongoing transaction confirmations from a provider.

## Video (required)

A short screen recording (under 2 minutes, unlisted on YouTube or a shared Drive link) showing:

1. Onboarding: the explanation screen, choosing senders, then Android's SMS permission prompt.
2. A MoMo payment text arriving, and the transaction appearing in Activity with its amount, fee and balance.
3. A payment started in tunga through MoMo, then marked as confirmed by MTN's text.
4. Profile → message settings: turning senders off.

Use a test phone or made-up balances, so no real numbers are shown.

## Prominent disclosure (shown in the app before the permission prompt)

Onboarding shows this on the sender screen, before Android's prompt (from 0.60.0; plan step 2):

> tunga reads payment texts from the senders you turn on, such as MTN Mobile Money and Bank of Kigali, to record your transactions and balances. Other texts are never read. Everything stays encrypted on your phone and is never sent anywhere. You can change this anytime in Profile.

Before 0.60.0 it read: "tunga reads texts only from the senders you turn on, and they stay on your phone. You can change this anytime in Profile."
