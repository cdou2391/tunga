# tunga store listing

Copy these into Play Console → Grow users → Store presence → Main store listing, and Policy → App content. Character counts are checked.

## App name (30 characters max)

tunga: Budget & money tracker

*29 characters. "MoMo" is left out of the name: it's MTN's trademark, and a third-party name in the title is a common reason Play rejects a listing. The description says which services tunga works with, and that it isn't affiliated with them.*

## Short description (80 characters max)

Track spending from your MoMo and bank texts, plan payments and set budgets

*75 characters.*

## Full description (4,000 characters max)

tunga keeps track of your money in Rwanda, without the typing.

When MTN Mobile Money or Bank of Kigali texts you about a payment, tunga records it: the amount, the fee, the balance and who it went to. Your accounts stay up to date on their own, and everything stays on your phone.

**Every account in one place**
• Mobile money wallets, bank accounts, cards, cash and savings, in francs or dollars
• Balances follow your payment texts and notifications
• Net worth at a glance, with amounts you can hide with one tap

**Pay from tunga**
• Send money, pay merchants by code or QR, buy airtime and pay bills through MoMo
• Saved beneficiaries, so a payment takes a few taps
• Merchants you've paid before suggested when you're nearby
• Every payment confirmed and recorded once the provider's text arrives

**Know what you can spend**
• Monthly budgets for food, transport or anything else, with how much is left
• Safe to spend: what's left for the rest of the month once bills, goals and essentials are set aside, and about how much a day
• Goals for saving up or paying down a debt

**Plan what's coming**
• Planned payments for rent, school fees and subscriptions, with reminders
• Planned income, such as a salary, so you know what's still coming in
• Loans and their installments, with what's left to repay

**See where it went**
• Insights for each month: money in, money out, and what's still due
• Spending by category, sorted for you once you've categorised someone a few times
• Trends over months, and fees counted so you see what they cost you

**Private by design**
• No account, no ads, no tracking
• Your data is encrypted on your phone and never sent to a server
• tunga reads only texts from the payment senders you choose
• Fingerprint lock, and backups encrypted with your own password

tunga is made in Kigali for the way money moves in Rwanda. It works with texts from MTN Mobile Money and Bank of Kigali, and isn't affiliated with or endorsed by them.

*About 1,970 characters.*

## Category and contact details

- **App or game:** App
- **Category:** Finance
- **Tags:** Budgeting, Personal finance, Expense tracker (choose up to 5 from Play's list)
- **Free or paid:** Free
- **Contact email:** info@corecrest.tech (shown publicly on the listing)
- **Website:** https://corecrest.tech/
- **Privacy policy:** https://tunga.corecrest.tech/privacy-policy/

## Graphics

| Item | Requirement | Status |
|---|---|---|
| App icon | 512×512 PNG, 32-bit, under 1 MB | `assets/brand/tunga-play-icon-512.png` |
| Feature graphic | 1024×500 PNG or JPG, no transparency | `playstore/graphics/feature-graphic.png` |
| Phone screenshots | 2 to 8, 9:16, 320 to 3,840 px a side | `playstore/graphics/01-…08-*.png`, 1080×1920 |

To remake them: `flutter test playstore/screenshots_test.dart` (the app's screens with made-up data, into `playstore/screenshots/`), then `bash playstore/graphics/make.sh` (captions and feature graphic, with Chrome).

**The 8 screenshots, in order, each with a caption on the image:**

1. Home: "Every account, up to date on its own"
2. Onboarding, "It tracks itself": "Recorded from your payment texts"
3. Pay: "Pay merchants, send money, buy airtime"
4. Insights → To spend: "Know what's safe to spend"
5. Budgets: "Budgets that follow your spending"
6. Insights → Month: "See where it went"
7. Planned payments: "Never miss rent or school fees"
8. Goals: "Save up for what matters"

Alternatives in the same folder: `alt-activity`, `alt-loans`, `alt-senders`.

## Release notes for the first Play release (500 characters max)

The first release of tunga on Google Play. Track spending from your MTN Mobile Money and Bank of Kigali texts, pay through MoMo, set budgets, see what's safe to spend, and plan payments and income.

## App access (Policy → App content → App access)

**All functionality is available without special access.** Then add these instructions:

> No login is needed. On first launch, tap "Not now" under "Allow message access" to try tunga without SMS or notification access, then add an account by hand under Accounts. Payment texts can't be shown in review, because they come from MTN Mobile Money and Bank of Kigali in Rwanda; the SMS declaration video shows them being read. Payments are made by dialling MoMo USSD codes on an MTN Rwanda SIM, so they can't be completed outside Rwanda.

## Ads

No, the app doesn't contain ads.

## Content rating (IARC questionnaire)

- **Category:** All other app types (reference, productivity, finance, etc.).
- Violence, sexuality, language, controlled substances, crude humour, fear: **No** to all.
- Gambling or simulated gambling: **No**.
- Users interact or exchange content with each other: **No**.
- Shares users' location with other users: **No**.
- Allows purchase of digital goods: **No**. (MoMo payments are to real merchants and people, outside the app, by USSD.)
- Unrestricted internet access, such as a browser: **No**.

Expected rating: Everyone / PEGI 3.

## Target audience and content

- **Target age groups:** 18 and over only.
- **Appeals to children:** No.

## Other App content declarations

- **News app:** No.
- **COVID-19 contact tracing or status:** No.
- **Government app:** No.
- **Health apps:** No.
- **Data safety:** see `data-safety.md`.
- **Financial features:** see `financial-features.md`.
- **Sensitive permissions → SMS and Call Log:** see `sms-declaration.md`.
