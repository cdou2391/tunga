# tunga Merchant Places Plan

How tunga remembers where the person pays merchants, so Pay can suggest the
merchant they're standing at. Locations are recorded only while paying a
merchant in tunga, stay encrypted on the phone, and are used only when Pay is
open. tunga never follows the person's location in the background.

## Tracker

| Phase | What | Status |
|---|---|---|
| 1 | Recording places: opt-in, permission, data and backup | Done (not yet released) |
| 2 | Nearby merchants on Pay | Done (not yet released) |
| 3 | QA, privacy policy, docs and release | In progress |
| Later | Notifications at a merchant (background location) | Not planned |

Statuses: Not started, In progress, Done, Blocked. Tick tasks as they land; note
the commit or release beside the ones that need it.

## Rules that never bend

1. A location is read only while tunga is open and the person is paying a
   merchant or has Pay open. Never in the background, never from a text.
2. Places never leave the phone, except inside the person's own encrypted
   backup.
3. Only a payment that went through keeps its place. A failed, cancelled or
   expired payment keeps nothing; if it's later found to have gone through, its
   place is kept then. A payment reversed after posting loses its place.
4. Reading the location never delays or blocks a payment. No reading, no place.
5. It's off until the person turns it on, and "Forget places" deletes every one.
6. A suggestion only fills in the merchant. The person still reviews and
   confirms the payment as today.

## Decisions

| Decision | Why | Status |
|---|---|---|
| Foreground location only. No background location, geofencing or "you're at Simba" notifications. | Background location needs a Play declaration and review, costs battery, and breaks tunga's on-phone privacy stance. Revisit only if in-app suggestions prove useful. | Proposed |
| Precise location (`ACCESS_FINE_LOCATION`), with `ACCESS_COARSE_LOCATION` as Android requires. If the person allows only approximate, places aren't recorded. | Approximate is about 3 km wide; merchants are tens of metres apart. | Proposed |
| Android's own `LocationManager` through a small native channel (`LocationManagerCompat.getCurrentLocation`), no plugin and no Google Play services. | Same approach as the contact picker; works on phones without Play services. | Proposed |
| Opt-in from an offer on the first merchant payment ("Remember where you pay merchants?"), then Android's prompt. A switch and "Forget places" in Profile. | Your call (16 Nov 2026). Asked in context, when its use is obvious. | Agreed |
| The place is read when the payment is dialled, held on the payment, and becomes a place only once the payment is posted (by text or "Yes, it went through"). | The person is at the merchant when they dial; confirmation can come minutes later, elsewhere. A failed payment can still be overruled to completed, so the held reading stays until then. | Agreed |
| One reading: a fix from the last 2 minutes, or a fresh one within 10 seconds. Kept only if accurate to 100 m or better. | Indoor readings are often poor; a bad place makes bad suggestions. | Proposed |
| Places are keyed by merchant code, not beneficiary. | Most merchants paid aren't saved as beneficiaries. A saved merchant shows by its name. | Proposed |
| Up to 10 places per merchant; the oldest goes first. | Readings scatter indoors; several give a truer spot. | Proposed |
| Suggestions: up to 3 merchants within 75 m plus the reading's accuracy, nearest first, then most paid. | Markets and malls put many merchants close together. | Proposed |
| A suggestion fills in the merchant code only, never an amount. | Your call (16 Nov 2026). Amounts vary at shops, and the person types what they're paying. | Agreed |
| Payments tunga only learns about from texts (MoMo outside tunga, BK card purchases) get no place. | Locating them means background location. | Proposed |
| Turning on location needs a full release and a new APK. Phase 2 can follow as a patch. | A patch can't add a permission or native code. | Proposed |

## How it fits what tunga has

| Need | tunga already has | New work |
|---|---|---|
| Know a merchant payment was dialled | Payment intents with destination kind `MERCHANT_CODE`, attempts with `started_at` | Read a place when the attempt starts; hold it on the intent |
| Know it went through | Statuses `CONFIRMED_BY_MESSAGE`, `USER_REPORTED_COMPLETED`, `COMPLETED` | On those, save the held place; on failure, drop it |
| Name the merchant | Beneficiaries with merchant-code destinations | Show the saved name, else the code |
| Encrypted storage and backup | SQLCipher database; backups copy the whole database | New table, included automatically |
| Native calls | Method channels in `MainActivity` (contacts, backup, reminders) | A `location` channel: permission state, ask, one reading |
| Settings | Profile switches (fingerprint, Read Messages) | "Remember merchant places" switch and "Forget places" |
| Pay screen | Merchant mode with the keypad and beneficiary picker | Nearby chips above the code |

## Data (schema v24)

`merchant_places`

| Column | Type | Notes |
|---|---|---|
| `id` | TEXT PK | UUID v7 |
| `merchant_code` | TEXT NOT NULL | As stored on the destination |
| `latitude` | REAL NOT NULL | Rounded to 5 decimals (about 1 m) |
| `longitude` | REAL NOT NULL | Rounded to 5 decimals |
| `accuracy_m` | REAL NOT NULL | 100 or less |
| `payment_intent_id` | TEXT UNIQUE | The payment it came from |
| `recorded_at` | TEXT NOT NULL | UTC |

- Index on `merchant_code`.
- The held reading before confirmation lives on `payment_intents` as nullable
  `place_latitude`, `place_longitude`, `place_accuracy_m`, cleared once saved or
  dropped. It never outlives the payment's final status.
- The switch and the offer's state live in a new `app_settings` table, so they
  come back with a restore. A restored phone without location permission keeps
  the places but doesn't record until it's allowed.

## Phase 1 — Recording places

- [x] Manifest: `ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION`. No
      background location.
- [x] `PlaceReader.kt` and `lib/places/`: a `PlaceReader` interface (state,
      ask, one reading with a timeout) and its Android channel, faked in tests.
- [x] Migration v24: the table, index and held-reading columns. Upgrade test
      from v23 with payments.
- [x] Read when a merchant attempt starts, without awaiting it before dialling.
- [x] Save once posted; nothing for a failed, cancelled or expired payment unless
      it's later found to have gone through; a reversal removes it; a retry reads
      again.
- [x] Keep 10 per merchant.
- [x] Offer before the first merchant payment is dialled: "Not now" asks once
      more 5 merchant payments later, then never; "Turn on" asks Android, and
      anything short of precise leaves it off without asking again.
- [x] Profile → Merchant places: "Remember places" switch, "Forget places" with
      a confirm. Turning it off stops recording but keeps places until forgotten.
- [x] Permission blocked: the switch says to allow it in the phone's settings;
      on without precise location shows "Needs precise location".
- [x] Backup and restore carry places; a restored phone without permission keeps
      them but doesn't record.
- [x] Tests: saved on confirm, dropped on fail, never blocks dialling, poor
      accuracy skipped, approximate-only skipped, the 10 limit, forget, backup.

## Phase 2 — Nearby merchants on Pay

- [x] Opening Pay → Merchant takes one reading (cached up to 2 minutes), only if
      the switch is on and permission granted.
- [x] Match: distance by haversine to each place; a merchant is near if any of
      its places is within 75 m plus the reading's accuracy.
- [x] Rank nearest first, then by payments in the last 90 days. Show up to 3
      chips above the code: saved name, else the code.
- [x] Tapping a chip fills in the code only; the amount stays as typed.
- [x] No reading, nothing near, or the person already typing: no chips, no
      message.
- [x] Tests with fixed places: two merchants in one mall, one beyond range, a
      poor reading, the switch off.

## Phase 3 — QA, privacy policy, docs and release

- [ ] Privacy policy: a "Merchant places (optional)" section. What's read, when,
      that it stays on the phone, how to forget it. Drafted below; to publish.
- [ ] Play data safety: stays No collected (nothing leaves the phone); confirm
      no location goes to Shorebird or anything else.
- [x] About: one line under privacy.
- [x] README and this tracker.
- [ ] Device checks: outdoors, indoors, location off, permission denied, approximate
      only.
- [ ] One full release for both phases (both are built), with a new APK.

## Privacy policy text (draft)

To add to the policy as "Merchant places (optional)":

> If you turn on Remember places, tunga reads your phone's precise location
> once when you pay a merchant from tunga, and keeps it only if the payment goes
> through. When you open Pay, tunga reads your location once to suggest
> merchants you've paid nearby. tunga never reads your location in the
> background or when you're not paying. Places are stored encrypted on your
> phone and in your own backups, and are never sent anywhere. Turn it off or
> choose Forget places in Profile at any time.

## Open items

- Show a small map of a merchant's places on its beneficiary page? (Needs a map
  library or tiles, which means network use; likely no.)

## Risks

- Indoor readings can be 100 m or worse, so many payments will save no place.
  Suggestions grow slowly.
- A merchant that moves (a market stall, a mobile agent) gets scattered places;
  the 10-place limit and nearest-first ranking keep it from dominating.
- Adding location makes tunga ask for a third sensitive-looking permission after
  SMS and notifications; the in-context offer and opt-in keep it from feeling
  like tracking.
- Users may assume tunga tracks them; the privacy policy, About line and
  "Forget places" must be plain about what it does.
