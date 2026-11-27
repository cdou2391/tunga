# Paying from Bank of Kigali through BK Mobile

tunga pays from a Bank of Kigali account by opening BK Mobile with the transfer
filled in. BK Mobile looks up the account holder, asks for a reason, and takes
the PIN. tunga never sees credentials, and opening BK Mobile is never treated
as a payment.

## The link

```text
bkmobile://pay/transfer/{account}
bkmobile://pay/transfer/{account}?amount=10000&currency=RWF
```

These are the formats BK's own QR codes were seen to carry. They are not a
published contract. `lib/payments/rails/bk_link.dart` reads and builds exactly
these two and refuses anything else: other schemes, hosts or paths, a port,
user info or fragment, encodings, spaces, unknown, duplicate or empty
parameters, an amount without its currency (or the reverse), a currency other
than RWF, and an amount that isn't a whole number from 1 to 999,999,999. Only
15-digit account numbers are accepted, because every BK account seen so far
has 15 digits.

## What was checked on a device (27 November 2026)

This was done on a Pixel 10 Pro running BK Mobile 1.46.7 (`rw.bk.bankofkigali`), signed in.

| Check | Result |
|---|---|
| BK Mobile declares a `bkmobile` VIEW handler that other apps may open | Yes: it is exported and BROWSABLE |
| Link with BK Mobile closed | Opens **Transfer to** with the account filled in |
| A made-up account | BK Mobile says "This account number does not exist" |
| A real account | BK Mobile fills in the holder's name itself |
| `amount=100&currency=RWF` | The amount screen shows RWF 100 |
| Link while BK Mobile is open on another screen | Once ignored, once worked; opening it as a new task (`NEW_TASK \| CLEAR_TASK`) worked every time |
| Reason (Description) | Required by BK Mobile; the link can't fill it in |
| Source account | Chosen in BK Mobile (it defaulted to the current account) |

No transfer was authorised.

Still unchecked:
- starting while logged out of BK Mobile;
- whether the prefilled amount can be edited in BK Mobile;
- the exact texts BK sends after a transfer made in BK Mobile (matching uses BK's existing transfer and alert formats).

## How it fits

- **Funding.** A Bank of Kigali `BANK` account in RWF pays through `Bank of Kigali`, just as an MTN MoMo wallet pays through USSD (`fundingProviderFor`). Migration 34 adds this to existing accounts and leaves alone one that was turned off.
- **Rail.** `BkAppRail` (`bk-app`) pays only other BK accounts. Transfers between BK accounts are free, so its fee is 0, unless BK's text says otherwise. It reports `started` when BK Mobile opened and `failed` when it didn't (`MISSING`, `UNTRUSTED` or `FAILED`). It never reports success.
- **Launcher.** `BkApp.kt` opens only `rw.bk.bankofkigali`, after checking its signing certificate against `SIGNERS`, and passes it only a link matching the strict pattern. Package visibility is limited to that one package, and there is no `QUERY_ALL_PACKAGES`.
- **Matching.** A BK transfer text (full credited account) or alert (only the source digits) settles exactly one waiting BK payment by amount, recipient when given, source account digits, and time (the same Kigali day for day-only texts). Two possible matches are left to the person. The second text about the same transfer is a duplicate. Nothing is posted until a text or the person says it went.
- **Pay.** With a BK account selected, Pay is a transfer to a BK account. You can type the 15-digit number, choose a saved beneficiary, paste a number or BK link, or scan a BK code. A code from any account switches to the BK account. A code asking for an amount sets it, and it can't be typed over; entering another account frees it.

## Before release

- [x] `SIGNERS` in `BkApp.kt` holds BK Mobile's signing certificate SHA-256, `2FCD9377…0C0126`. It was read from BK Mobile 1.46.7 as installed from Google Play, and Android reports the same signer, with no earlier ones.
- [ ] Bank of Kigali's agreement to third-party use of the link.
- [ ] A real transfer, to collect the texts BK sends after one.

## Not built yet

- Receiving money with a generated BK code. This waits on BK's agreement, because it means generating codes in BK's format.
- Importing a QR from the gallery.
