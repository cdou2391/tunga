# tunga: onboarding redesign

The goal is for the first open to say three things: know your money, move it, stay in control. It should then reach the person's own money as fast as possible. Other features come later, through suggestions where they apply (see `TUNGA-PROGRESSIVE-DISCOVERY-PLAN.md`), not through more intro pages.

## Decisions (3 Dec 2026)

- **Three releases**, tested between each:
  1. Trust and correctness.
  2. Intro animations.
  3. Setup pictures, Getting ready with real counts, Home without accounts.
- **Notification access** is a separate, explained choice. It's offered only to someone who went on without SMS access. It's never opened automatically.
- **No translation setup yet.** Strings stay in the code like the rest of the app. Move the whole app at once when Kinyarwanda is planned.
- **Page 3 shows "Safe to spend"**, the label the app itself uses (the code calls it To spend). Headline: "Know what you can afford."

## What existed (0.71.1)

- **Sending money:** MoMo goes through USSD and stays unconfirmed until its text arrives. BK payments open BK's own app.
- **To spend:** `lib/insights/to_spend.dart`. It's provisional without a cushion or an essential budget.
- **Built:** suggestions (M2), budgets, goals, loans and planned payments.
- **Accounts:** found in texts, or added by hand with the account form.
- **Database:** encrypted with SQLCipher. The fingerprint lock doesn't do the encrypting.
- **Reading texts:**
  - Past SMS: the inbox query asks Android only for the chosen senders.
  - New SMS: all of them reach tunga's receiver, and texts from other senders are thrown away.
  - Notifications: only the SMS app's notifications from chosen senders are processed. When tunga is closed, only MoMo notices are kept, so payment notifications that arrive then are missed.
- **Past-text import:** runs on the main isolate in chunks. It counts as done only once it finishes, so an interrupted import runs again on the next start. Unique keys mean nothing is recorded twice.
- **No translation setup, no Kinyarwanda.**

## Release 1: trust and correctness (built)

- Step 1 starts with a choice: "Find accounts automatically" (recommended) or "Add accounts yourself". Nothing is asked for until one is chosen.
- **SMS screen:**
  - It explains what tunga does with texts, above the providers and before the request.
  - Each provider shows its sender IDs.
  - The button reads "Allow SMS access". The other way on is "Continue without SMS access".
- **Refusing SMS access** leads to adding accounts by hand. Nothing else is asked for or opened.
- **"Continue without"** saves no senders. They're saved only if notification access is then turned on to use them.
- **Notification opt-in:** its own explanation, covering:
  - No past texts.
  - Notifications are visible to tunga, and only the chosen providers' messages are used.
  - Payments can be missed while tunga is fully closed.
  - How to turn it off.
- **No accounts found in texts** offers adding them by hand, instead of carrying on to an empty app.
- **Adding by hand** uses the existing account form, which asks for a balance or 0, so an unknown balance is never treated as zero. Each added account is shown, with "Continue" or "Add another account".
- **Found accounts** say "We found N accounts." and explain that balances are the latest in texts, not live from the bank. Every part of step 1 says "STEP 1 OF 2".
- **Where setup was left is saved** (`OnboardingCheckpoint`): in step 1, or step 1 done.
  - Setup left partway carries on there, even if accounts were added.
  - Someone with accounts and no checkpoint used the app before setup existed, and skips it as before.
- **Fingerprint step:**
  - Says "Keep your money private." and makes clear the data is already encrypted.
  - Too many tries says to wait. The lock stays locked in that case, as for a refusal.
- **Getting ready** has no set wait. It's titled "Getting your money organised.", its labels are "Importing your transactions" and "Finding useful suggestions", and its button is "Go to Home".
- **Home's suggestion** moves between Accounts and Quick send.

## 0.73.0: approve what was found in the texts (built)

What setup does now:
- **Getting ready** imports the past texts, then looks for regular income, regular payments and people paid often (the same detection as Home's suggestions).
- **Then up to three screens** appear before Home, one per kind, each only if something was found: "Your regular income.", "Your regular payments.", "People you pay often."
- **Rows start ticked**, so approving is one tap.
- **The buttons:**
  - "Add N plans" or "Save N people" creates them straight away (`addSuggestion`): a monthly plan from its next usual day, or a saved person with their past payments linked.
  - Tapping a row opens the usual form, filled in, so it can be changed first.
- **Anything unticked, or a whole screen answered "Not now",** stays a suggestion for Home to offer later (user's decision).
- **"Go to Home" on Getting ready skips the review screens.** Home suggests what was found instead.

Known gaps:
- Approving income here doesn't offer to start months on payday, as Home's suggestion does.
- Plans get no category and no account.
- Spotting needs records going back at least four whole months.

## Release 2: intro animations (built)

The three pages get new pictures, each telling one story with made-up figures that add up:
1. **Know:** three accounts, then a total balance (not net worth), then a payment text turning into a transaction, updating its account and the total.
2. **Move:** pick a person, an amount and the MoMo account to pay from, then a "started" state. It must not say paid until the text arrives, as in the app.
3. **Control:** available money, minus plans, loans, goals and budgets, leaves the amount Safe to spend, with no double counting.

How they behave:
- Tapping a picture replays it, without touching real data.
- A picture plays when its page shows and stops when the page doesn't. Nothing loops.
- With reduced motion, each picture shows its final frame.
- Built from widgets and the existing tokens, with no new animation dependency.
- The intro copy changes together with these pictures.

As built in 0.74.0 the pictures were drawings. **0.75.0 replaces them with the app's own screens in miniature** (user's request), laid out at a phone's width with the app's styles and scaled into the picture:
- **Page 1, Home:** net worth counts up to 754,602 (MoMo 512,400, Bank of Kigali 230,000, cash 12,202), with assets, liabilities, quick actions and the MoMo card. MTN's text about paying 8,500 at City Market drops in as a notification. Home then scrolls down a little as the MoMo card lights up and drops to 503,900, and net worth to 746,102.
- **Page 2, Pay:** Send money from MoMo (503,900). Eric N. is chosen and the 25,000 suggestion tapped, each tap marked. Then the payment's screen comes in from the right: "Waiting for MTN MoMo's message", with the app's wording, until "Payment confirmed".
- **Page 3, Insights → To spend:** recorded 750,000. The bar is carved as planned payments and goals (505,000: rent, a loan repayment and school fees), essential budgets (120,000) and a 25,000 cushion are taken off, leaving 100,000 safe to spend, RWF 5,000 a day for 20 days.
- **The engine:** each story is one `_Story` clock, under 3.1 s, with no loops. A page that leaves stops; it replays on its return or on a tap. Nothing inside a picture can be tapped on its own.
- **Fit:** a picture takes the space the words leave (at least 220 high, scrolling below that), so a short phone shows it smaller.
- **Checked:** rendered in light and dark mode, frames captured mid-story, and stepped through every 100 ms in tests. Smoothness on real low-end phones is still unmeasured.

## Release 3: setup pictures, Getting ready, Home without accounts (built)

As built:
- **Setup choices** each have a small picture that plays once after its card lands: a text passing along to an account that's ticked as found, and an account's name and balance being typed in.
- **Account search** shows the texts beside an account. It moves only when the texts have really been read, then says how many it's looking through. The bar under it shows no share, as the search can't report one.
- **Fingerprint:** an account card, then a lock coming down on its corner as its balance turns to dots. It shrinks to fit a short phone.
- **Getting ready** is a checklist with real counts: accounts added, transactions recorded so far (with a bar that fills as texts are read), then "Finding useful suggestions". Each is ticked once done.
- **Home with no accounts** says "Your money starts here." with "Add an account" and "Find accounts from SMS", and shows no net worth or Accounts section. Finding goes straight to the accounts found, or first to message settings to allow SMS access.
- **Home while texts import** says so under the totals, with how far along it is, and refreshes once the import is done.

Planned:

- Small pictures for the two setup choices, the account search (moving only with real progress) and the fingerprint (a card getting a lock).
- Getting ready shows real counts: accounts added and transactions imported. Steps that can't report progress get a progress bar without a percentage.
- Home with no accounts says "Your money starts here.", with "Add an account" and "Find accounts from SMS", and shows no zero net worth.
- Home shows that an import is still running while it runs, and doesn't present partial totals as final.

## Open: Play policy

- **SMS:** the explanation and an explicit button come before Android's dialog. `playstore/sms-declaration.md` covers the exception for money-management apps. Approval hasn't been confirmed here.
- **Notification access:** I didn't find it among Play's restricted permissions. The User Data policy's rules (an in-app explanation first, then an explicit tap to agree) apply, and the opt-in screen follows them. I couldn't confirm against Google's current pages whether a declaration is needed. Check before release in Play Console under "Permissions and APIs that Access Sensitive Information".

## Not possible from here

- Screen recordings.
- Measuring smoothness on low-end phones.
- Checking everything on a real phone.

The rendered screenshots (`playstore/screenshots/onboarding-*`) are light mode only.
