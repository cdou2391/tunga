# tunga

A payments-first personal finance app for Rwanda, built with Flutter for Android first.

tunga is a separate codebase. Menya/Montra is a working example to learn from, so nothing here depends on it or copies from it.

- [Product requirements](docs/TUNGA-PRD.md)
- [MVP implementation plan](docs/TUNGA-MVP-IMPLEMENTATION-PLAN.md)
- [SMS reading plan and tracker](docs/TUNGA-SMS-PLAN.md)
- [Loans and planned payments plan and tracker](docs/TUNGA-LOANS-PLANNED-PAYMENTS-PLAN.md)
- [Merchant places plan and tracker](docs/TUNGA-MERCHANT-PLACES-PLAN.md)
- [Budgeting plan and tracker](docs/TUNGA-BUDGETING-PLAN.md)
- [To spend plan and tracker](docs/TUNGA-TO-SPEND-PLAN.md)

## Android package

The app ID is `tech.corecrest.tunga`. Android installs it alongside the previous package. To carry data over, create an encrypted backup in the previous app and restore it in tunga.

Publish the first tunga build as a full Shorebird release. Verify the Shorebird app association and configure a separate app ID in `shorebird.yaml` if the previous package will continue to receive patches independently.

## Development

Category management is available under **More → Categories**, with separate
expense and income lists. Categories can be added, renamed, assigned an icon,
archived, and restored. Names are trimmed and must be unique within their type,
including archived categories. Uncategorized and the internal Fees category are
protected. Archiving hides a category from new selections while preserving its
transactions and already-saved payments. Automatic airtime capture uses the
built-in category's ID; if archived, new captures use Uncategorized. Schema v9
adds stable icon keys and preserves existing categories and their icons.

Categories also come from habit (`lib/categories/category_habits.dart`): when
the last 3 categorised transactions with someone (a saved beneficiary, else
the number or merchant code, else the name when the number is masked) agree,
an Uncategorized one with them takes that category, money in or out. Only
Uncategorized transactions change; ones still awaiting SMS review, reversed
ones, loan and fee categories don't count. It runs after each recorded text
(after planned-payment linking, so a plan's category comes first) and when the
app opens. Choosing a saved beneficiary in Send money or Add transaction picks
their usual category unless one was chosen.

**Profile → Accent colour** offers Green (the default) and Steel blue. The
choice applies immediately across the app, is saved independently of dark mode,
and is restored on launch. Financial status colours retain their meaning.

**More → Check for updates** checks the installed release's stable Shorebird
track and downloads an available patch. The same update controller checks once
after the first frame of each fresh app opening, without waiting before showing
Home or opening the database. There are no resume-triggered or periodic network
checks. A download already running in the engine is observed through local
metadata for up to a minute. Native launch-time updates remain enabled for
rollback recovery. Home shows a dismissible notice when an update is ready;
The update checker shows the installed patch and supports manual checks. **Restart to apply**
asks for confirmation, then uses a private Android helper process to restart the
main process without clearing app data. This native restart support needs a new
APK baseline. The checker does not check for newer full APK releases.

Requires Flutter 3.47.8 and Java 17.

**Profile → Read Messages** lists the exact supported sender IDs: `M-Money`
(MTN transactions), `BKeBANK` (Bank of Kigali transactions), `BK BANK` (Bank of
Kigali account alerts), `BKCardalert` (Bank of Kigali card alerts) and `MoMo`
(service notices). Older spellings such as `BKeBank` and `BK Bank` count as the
same senders; `BK Cards` is never read. Each sender has its own switch, saved in
native Android preferences and applied before any message content is read,
including while Flutter is closed. Turning a sender off leaves saved
transactions and notices intact. See [Reading texts](#reading-texts).

```bash
flutter pub get
```

```bash
flutter analyze
```

```bash
flutter test
```

```bash
flutter run
```

The encryption tests need a connected Android device, because they use the real SQLCipher build and Android Keystore.

**Warning:** when `flutter test` finishes on a device, it can uninstall the app under test and delete its data. Never run these tests on a device with a tunga install you need to keep.

```bash
flutter test integration_test -d <device-id>
```

## Project layout

| Path | Holds |
|---|---|
| `lib/data/database/` | The encrypted database, its key, and the schema migrations |
| `lib/ledger/` | The accounting rules: posting, balances, and corrections |
| `lib/accounts/` | The account screens |
| `lib/transactions/` | Adding transactions, transfers, corrections, and Activities |
| `lib/widgets/` | Form fields shared across screens |
| `lib/theme/` | Colors, spacing, and the Material theme |
| `lib/app/` | App startup |
| `lib/payments/` | Payments, reading providers' texts, the history import and account finding |
| `lib/beneficiaries/` | Saved recipients, and linking transactions to them |
| `lib/contacts/` | Picking one number from the phone's contacts |
| `lib/places/` | Merchant places: reading the location while paying, and nearby merchants |
| `lib/notifications/` | Notifications: MoMo notices, new accounts and transactions to confirm |
| `lib/planned/` | Planned payments: due dates, settling, suggestions from texts and reminders |
| `lib/loans/` | Loans, their installments and repayments |
| `lib/budgets/` | Budgets: limits by category or group, each month, against what was spent |
| `lib/backup/` | Encrypted backups and restore |
| `lib/onboarding/` | First-time setup |
| `lib/profile/` | Profile, Read Messages, and About (opened from More) |
| `integration_test/` | Tests that need a real device |

The design behind these is in the [data model](docs/TUNGA-DATA-MODEL.md).

## Reading texts

tunga reads money texts from the chosen senders and records them. Everything
stays on the phone; no text or anything taken from one is sent anywhere.

- **SMS access** (`READ_SMS` and `RECEIVE_SMS`) is optional and asked for in
  setup. tunga reads the inbox for the chosen senders only, hears each new text
  as it arrives (even while closed, held in an Android Keystore-encrypted
  backlog until recorded), and catches up on open and on return. Without it,
  **notification access** reads new messages from the default SMS app instead,
  but can't read past texts.
- **Past texts.** Once SMS access is allowed and there's an account to record
  to, tunga imports the last 6 months, oldest first. Each account's history
  starts at its oldest text with a balance, and money that moved without a text
  is recorded as "Not in your texts" once two texts agree on the gap. It can be
  run again from Read Messages.
- **Checking texts.** Each account's balance is followed from text to text. A
  text whose balance follows on is confirmed; any other recorded text waits in
  **Notifications → To confirm** (It's mine / Not mine, or Confirm all).
  Confirmed transactions name their sender, such as "Confirmed by M-Money".
- **Accounts found.** After SMS access in setup, and on Accounts, tunga offers
  the accounts its texts are about: MoMo, and Bank of Kigali accounts by the
  last 4 digits, each with its latest balance. Only accounts whose texts follow
  on start ticked. The MoMo number is worked out from transfers both BK and MTN
  texted. Accounts turned down aren't offered again. New ones that appear in
  later texts show under **Notifications → New accounts**.
- **Beneficiaries.** Saving a beneficiary links their past transactions, and
  new texts are linked as they arrive: by phone number, bank account or merchant
  code, or, for money received (MTN masks the sender's number), by the name MTN
  gives.
- **Contacts.** Send money and Add beneficiary can fill in a number from the
  phone's contacts. Android's own picker hands back only the contact chosen, so
  tunga has no contacts permission and keeps nothing from it. A number already
  saved picks that beneficiary; anyone else can be saved after the payment goes
  through.
- **QR codes.** **Pay → Merchant → Scan** reads a MoMo Pay QR code
  (`<code>@momopay`) on the phone with ZXing and fills in the merchant code, or
  the beneficiary it's saved for. Camera permission is asked on the first scan;
  nothing is sent anywhere and the picture isn't kept.
- **Merchant places.** Optional, offered before the first merchant payment and
  in **Profile → Remember places**. With it on, tunga reads the location once as
  a merchant payment is dialled and keeps it only if the payment goes through.
  **Pay → Merchant** then suggests up to 3 merchants paid nearby; a tap fills in
  the code. **Profile → Saved places** lists each merchant and where it was
  paid, with coordinates to copy. Foreground location only, never in the background; places stay in
  the encrypted database and its backups. **Profile → Place names**, off until
  turned on behind a dialog, names each place once ("KG 7 Ave, Kimihurura")
  with Android's `Geocoder`, which sends only the coordinates to the phone's map
  service. See the
  [merchant places plan](docs/TUNGA-MERCHANT-PLACES-PLAN.md).
- **Cards.** `BKCardalert` purchases are recorded on a tracked card by its last
  4 digits. Paid in another currency, the card's amount is how far its
  available balance fell, or else the latest published rate.

Real texts are never copied into the project; tests use made-up texts in the
providers' formats. The [SMS plan](docs/TUNGA-SMS-PLAN.md) tracks what's left.

## Planned payments and loans

**More → Planned payments** holds bills and other payments due once, weekly,
monthly or yearly. Each due date can be paid (Pay starts the payment), recorded,
linked to an existing transaction, skipped, or settled for a different amount.
A plan never changes a balance; only the transaction that settles it does. Texts
that look like a planned payment are offered in **Notifications → To confirm**,
never linked by themselves. Home shows what's coming up.

**More → Loans** tracks what's owed. A repayment counts as spending in full,
under Loan repayment, and the loan goes down by the principal only: from the
lender's balance after, or worked out from the rate. Installments are planned
payments of the loan. MoMo loan repayment texts are offered as repayments, and
MoMo loan payouts as new loans. Outstanding loans count in net worth as debt.

**Owed to you** (on the same screen) tracks money the person lent. It can be
added as already lent, lent now from an account, or from a payment already
recorded (**This was money lent** on the transaction). Lending counts as
**Lent** and repayments as **Repaid to you**, never as spending or income;
both are in Money out and Money in, and what's still owed counts in net worth.
Without a rate, a repayment is all principal, up to what's owed. Money received
by text from the borrower (by the name in the text, or their saved
beneficiary) after the loan was added is offered in **Notifications → To
confirm**, never linked by itself. Installments are expected income. Debt
goals and Progress cover only loans the person owes. Schema v31 adds this.

**Budgets** (**More → Budgets**) set a monthly limit for one expense category
or a group sharing one limit, Essential or Discretionary. A category is in one
budget at a time. Spent is counted exactly as Insights counts it, in the
months **Month starts on** gives, and a budget never stops a payment. Changes
apply from the current month on, so earlier months keep their limits and
categories; a limit can also be set for one month. Planned payments can be
included in a budget so the future To spend protects them once. Schema v33
adds this; see the [budgeting plan](docs/TUNGA-BUDGETING-PLAN.md).

**To spend** (**Insights → To spend**) shows what's safe to spend until the
end of the month (the one **Month starts on** gives), and about how much a
day. It's recorded balances of wallets, bank accounts, cash and prepaid cards,
less goal money reserved in them, planned payments due by the month's end
(overdue ones too), what essential budgets still need beyond their planned
payments, and a safety cushion per currency. Expected income isn't counted.
Without a cushion or an essential budget it says provisional; with no rate for
something an essential budget counts, it shows no figure. It only reads: the
cushion is kept in `app_settings`, with no new tables. See the
[To spend plan](docs/TUNGA-TO-SPEND-PLAN.md).

**Reminders.** Per plan, "Remind me" sets a phone notification at 9:00 Rwanda
time on the day, or 1 or 3 days before. It shows no amount unless asked to.
Reminders are set on the phone by Android's alarms; nothing is sent anywhere.

A repayment and the installment it settles are saved together or not at all.
The plan and tracker are in
[docs/TUNGA-LOANS-PLANNED-PAYMENTS-PLAN.md](docs/TUNGA-LOANS-PLANNED-PAYMENTS-PLAN.md).

## CSV export

**More → Data export** saves a CSV through Android's document picker or opens
the share sheet. Choose one or more accounts (including archived accounts),
all time, this month, or inclusive custom dates, and whether to include opening
balances. Only posted transactions are exported. Each selected tracked-account
entry has a row, with fees separate from principal; transfers keep each side's
own currency and signed amount. References, UTC timestamps, categories, notes,
recipients, evidence, and correction links are included. Stored incoming-message
FT IDs are available as provider references. Amounts use exact decimal text,
Unicode is UTF-8, and text that could become a spreadsheet formula is escaped.

CSV generation uses a detached read-only snapshot and formats it in a worker
isolate. Android writes through a background worker, exposes only its CSV cache
through a private FileProvider with temporary read grants, and requests no
storage permission. Saved documents stay where the user chooses; temporary
shared CSVs are cleaned after 24 hours when another export is created. CSV is
unencrypted and is not a restorable database backup. Native save/share support
requires a new APK.

## MoMo service notices

With the `MoMo` sender enabled, tunga captures informational messages from the exact sender `MoMo`. Home's notification bell counts unread notices, new accounts and transactions to confirm, and opens Notifications. Opening a notice marks it read; the inbox also offers **Mark all read**. The complete provider text is preserved, without interpreting maintenance windows or changing balances.

Android keeps up to 100 pending notices in an Android Keystore-encrypted backlog while Flutter is closed. A notice is acknowledged only after it is saved in the SQLCipher database. Repeated deliveries preserve the original notice and its read state. Service notices never enter the financial message parser or ledger. They're read from the SMS inbox with SMS access, or from notifications without it.

## Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) checks formatting, runs the analyzer, and runs the tests on every push to `main` and every pull request.

## Releases

Pushing a version tag runs those checks, builds a signed Shorebird APK and app bundle, registers the baseline release with Shorebird, and creates a GitHub release with generated notes. Distribute the APK from that workflow: patches only apply to the Shorebird build.

1. Update `version` in `pubspec.yaml`, and raise the build number after the `+`. Android refuses to install a lower build number over a higher one, so it must only ever go up.
2. Commit the change to `main`.
3. Tag that commit and push the tag. The tag must match the version, so `0.2.0+2` is tagged `v0.2.0`:

```bash
git tag v0.2.0
```

Push `main` and the tag together, so neither lands without the other:

```bash
git push --atomic origin main v0.2.0
```

A version with a suffix, such as `0.2.0-beta.1`, is published as a pre-release.

### Shorebird

tunga is linked to Shorebird through `shorebird.yaml`, which is bundled as an asset. Its app ID is public. Automatic update checks remain enabled: the app downloads available patches in the background on launch and runs them on a later launch.

Patches are signed with tunga's own key, so a stolen `SHOREBIRD_TOKEN` alone can't ship code to phones. Releases from 0.26.2 on embed the public key in `shorebird-public-key.pem` and accept only patches signed with its private key, which lives outside the repository and is the GitHub secret `SHOREBIRD_PATCH_PRIVATE_KEY`. Keep a backup of the private key somewhere safe: if it's lost, those releases can't be patched and need a full release instead. Earlier releases use the key Shorebird manages, and the patch workflow picks the right one from the release version.

Create a Developer service account/API key in the Shorebird organization and store the key as the GitHub repository secret `SHOREBIRD_TOKEN`. Keep it out of source control. This is separate from the Android signing key below; full releases and patches both reuse the existing Android signing secrets.

The release workflow pins Flutter 3.47.8 and runs:

```bash
shorebird release android --flutter-version=3.47.8 --artifact apk --no-tree-shake-icons
```

This generates both the AAB and APK. Keeping all icon glyphs makes the APK slightly larger, but allows Dart patches to use additional Material icons without changing the bundled font. Keep the same flag on every patch.

The first Shorebird-enabled build must have a higher version/build number than the installed release (next after `0.24.6+61`: `0.24.7+62`). Install its signed GitHub APK as a normal update; older, regular Flutter APKs cannot receive patches.

For a Dart update:

1. Commit and push the code, keeping the installed baseline's version/build number for that patch. Do not create a new version tag for a patch.
2. In GitHub Actions, run **Shorebird patch** on the branch containing the change. Choose `stage` and enter the exact installed baseline, including the build number, such as `0.24.7+62`. Leave the patch number blank. The workflow checks formatting, analysis and tests, then publishes only to `staging`.
3. Test the staged patch on a spare device or emulator. `shorebird preview --release-version=0.24.7+62 --track=staging` can reinstall the app and erase its data, so do not use it on a phone whose tunga data you need to keep.
4. Run **Shorebird patch** again with `promote`, the same release version, and the tested patch number from the log or Shorebird Console. This moves that existing patch to `stable` without rebuilding it.

Patch builds automatically use the Flutter version of their target release. Native/Android changes, new native plugins, Flutter upgrades, and new or changed bundled assets need a full release and a new APK. The workflow keeps Shorebird's native/asset compatibility checks enabled; do not bypass them to force a patch through.

If a patch needs to be withdrawn, use the Shorebird Console or:

```bash
shorebird patches rollback --release-version=0.24.7+62 --patch-number=1
```

See the official [release](https://docs.shorebird.dev/code-push/release/), [patch](https://docs.shorebird.dev/code-push/patch/), and [GitHub authentication](https://docs.shorebird.dev/code-push/ci/github/) guides.

### Signing key

Release builds fail without a signing key instead of falling back to the debug key, because users can't upgrade from a debug-signed build to a properly signed one.

Add these repository secrets under **Settings > Secrets and variables > Actions**:

| Secret | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | The keystore file, base64-encoded |
| `ANDROID_KEYSTORE_PASSWORD` | The keystore password |
| `ANDROID_KEY_ALIAS` | The key alias |
| `ANDROID_KEY_PASSWORD` | The key password |

Keep a backup of the keystore outside this repository. If it's lost, existing installs can't be upgraded with a new one. Never commit it or `android/key.properties`.

To build a release locally, create `android/key.properties`:

```properties
storeFile=release.jks
storePassword=...
keyAlias=...
keyPassword=...
```

`storeFile` is relative to `android/app`.
