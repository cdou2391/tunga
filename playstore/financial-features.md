# Financial features declaration

For Play Console → Policy → App content → Financial features. Every app must complete it; Finance apps are looked at closely.

## What tunga is, in Play's terms

tunga is a **personal finance and money management** app. It doesn't hold, move or lend money itself:

- It records transactions from the person's own provider texts, and ones they enter by hand.
- It makes payments only by **dialling the provider's own USSD codes** (MTN MoMo, such as \*182*8*1#) in the phone's dialer. MTN processes the payment, and the person confirms it with their MoMo PIN in MTN's own prompt. tunga never sees the PIN, and isn't a payment service provider, wallet or money transmitter.
- Loans in tunga are records of loans the person already has, or money they lent. tunga doesn't offer, arrange or advertise loans.
- No cryptocurrency, trading, investment, insurance or credit scores.

## Answers

On the question "Which financial features does your app provide?", tick only:

- **Personal finance / money management** (often worded as budgeting, expense tracking or financial planning).

Leave unticked:

- Banking, deposits, digital wallet or stored value
- Mobile payments and money transfers (tunga starts MoMo's own USSD flow but processes nothing; if a reviewer asks, use the explanation above)
- Personal loans, earned wage access, buy now pay later or any lending
- Cryptocurrency, trading, investment or insurance
- Debt management or credit repair services

If the form no longer offers a personal finance option, pick **"My app doesn't provide any financial features"** only if Play's help text says that covers tracking-only apps; otherwise pick the closest money management option and add the explanation above in any notes field.

## If asked for licences

tunga needs none: it doesn't provide a regulated financial service. Payments are processed by MTN Rwanda under its own licence, through the person's own MoMo account.

*This is the product's own account of what it does, not legal advice. The feature audit (`docs/audits/TUNGA-FEATURE-AUDIT.md`) recommends a qualified review of the payment initiation, SMS and branding before a public launch.*
