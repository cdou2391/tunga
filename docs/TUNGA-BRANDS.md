# Brands

Tunga recognises the companies, institutions and services it already knew
about before this registry: the mobile money and bank providers accounts are
set up with, the utilities MTN's texts name, and the subscriptions plans
already recognised. No brand was added that tunga didn't already know.

Everything lives in one place, `lib/brands/brands.dart`, and works offline.
`BrandResolver` (`lib/brands/brand_resolver.dart`) finds brands and
`BrandIcon` (`lib/brands/brand_icon.dart`) draws them. No other code matches
brand names.

## How a brand shows

1. Its logo filling a circle, where a logo file ships with the app.
2. Else its initial on its colour.
3. Else the caller's own icon, such as a plan's category icon.
4. Else the first letter of the name on a quiet tint.

A logo file that can't be read falls back the same way.

## How brands are matched

Matching is conservative and only ever changes how something looks. Brand
recognition never changes a category, an amount, a total or a budget.

- **A plan's name** (`forTitle`): the brand's name or an alias as whole
  words, anywhere in the name: `Netflix family` is Netflix, `Primetime gym` is
  nothing. A brand chosen in the form wins over the name.
- **Who a transaction paid** (`forCounterparty`): only the counterparty's
  name, never the description, and never the bank or wallet that processed it.
  The name has to be the brand, or start with it (`WASAC Ltd`). Aliases under
  3 letters don't count. Only payments and expenses are matched.
- **Searching in the form** (`search`): names and aliases starting with what
  was typed, or with a word in it starting with it. Brands for the type chosen
  come first. Banks and wallets are never offered.

## Logos and clearance

None of these logos is trademark-cleared.

- **Providers:** five full-colour logos, shipped since commit `fac7bd3`, are
  still awaiting the clearance PRD DEC-031 asks for.
- **21 subscriptions:** one-colour shapes from [Simple Icons](https://simpleicons.org)
  16.39.0, downloaded from the npm package as SVG into
  `assets/logos/simple_icons/`. They're drawn in white, or dark ink on a light
  colour, on the brand colour Simple Icons gives. The project is CC0 and none
  of these icons has a licence of its own in its data, so there's no copyright
  or attribution requirement. Simple Icons' disclaimer still asks users to
  "seek the correct permissions", and many brands publish guidelines, such as
  Netflix, Spotify, YouTube, GitHub, Figma, Duolingo, Zoom and Deezer. YouTube
  Premium uses YouTube's icon and PlayStation Plus uses PlayStation's, since
  Simple Icons has none of their own.
- **Not in Simple Icons:** Prime Video, Disney+, Apple One, Google One,
  ChatGPT, Microsoft 365, Canva, Adobe, Showmax, DStv, Canal+, Starlink,
  LinkedIn, Xbox, and every provider and utility. Several were removed at their
  owners' request. These show an initial on a colour, or the caller's icon.

Logo.dev was considered too. Its API allows storing logos, but it needs an
account key, grants no licence to the logos, and asks for attribution on its
free plan.

To add a cleared logo:

1. Put the file under `assets/logos/`. It's already covered by `pubspec.yaml`.
2. Set the brand's `logo: BrandLogo('assets/logos/<file>')`, with `zoom` to
   crop a margin the file has, or `inset` for a logo without a background.
3. Set `assetSource` to where it came from and the licence or permission.
4. Run `flutter test test/brands`.

## The registry

| Brand | ID | Aliases | Offered for | Category | Look |
| --- | --- | --- | --- | --- | --- |
| MTN MoMo | `brand:mtn_momo` | momo, mtn mobile money | — | — | `assets/logos/mtn_momo.png`, awaiting clearance |
| Airtel Money | `brand:airtel_money` | — | — | — | `assets/logos/airtel_money.png`, awaiting clearance |
| Bank of Kigali | `brand:bank_of_kigali` | bk | — | — | `assets/logos/bank_of_kigali.png`, awaiting clearance |
| BPR Bank | `brand:bpr_bank` | bpr | — | — | `assets/logos/bpr_bank.jpg`, awaiting clearance |
| I&M Bank | `brand:im_bank` | — | — | — | `assets/logos/im_bank.jpg`, awaiting clearance |
| Equity Bank | `brand:equity_bank` | — | — | — | caller's icon |
| Ecobank | `brand:ecobank` | — | — | — | caller's icon |
| Access Bank | `brand:access_bank` | — | — | — | caller's icon |
| GT Bank | `brand:gt_bank` | gtbank | — | — | caller's icon |
| NCBA Bank | `brand:ncba_bank` | — | — | — | caller's icon |
| Bank of Africa | `brand:bank_of_africa` | — | — | — | caller's icon |
| Zigama CSS | `brand:zigama_css` | zigama | — | — | caller's icon |
| WASAC | `brand:wasac` | — | Bill | water | caller's icon |
| REG | `brand:reg` | eucl, cash power, cashpower | Bill | electricity | caller's icon |
| Netflix | `brand:netflix` | netflix | Subscription | subscriptions | Simple Icons `netflix` (CC0) |
| Prime Video | `brand:prime_video` | prime video, amazon prime, prime | Subscription | subscriptions | initial on colour |
| Disney+ | `brand:disney_plus` | disney plus, disney | Subscription | subscriptions | initial on colour |
| YouTube Music | `brand:youtube_music` | youtube music | Subscription | subscriptions | Simple Icons `youtubemusic` (CC0) |
| YouTube Premium | `brand:youtube_premium` | youtube premium, youtube | Subscription | subscriptions | Simple Icons `youtube` (CC0) |
| Spotify | `brand:spotify` | spotify | Subscription | subscriptions | Simple Icons `spotify` (CC0) |
| Apple Music | `brand:apple_music` | apple music | Subscription | subscriptions | Simple Icons `applemusic` (CC0) |
| Apple TV+ | `brand:apple_tv_plus` | apple tv | Subscription | subscriptions | Simple Icons `appletv` (CC0) |
| Apple One | `brand:apple_one` | apple one | Subscription | software | initial on colour |
| iCloud | `brand:icloud` | icloud | Subscription | software | Simple Icons `icloud` (CC0) |
| Google One | `brand:google_one` | google one, google storage | Subscription | software | initial on colour |
| Gemini | `brand:gemini` | gemini, google ai | Subscription | software | Simple Icons `googlegemini` (CC0) |
| Claude | `brand:claude` | claude, anthropic | Subscription | software | Simple Icons `claude` (CC0) |
| ChatGPT | `brand:chatgpt` | chatgpt, chat gpt, openai | Subscription | software | initial on colour |
| Perplexity | `brand:perplexity` | perplexity | Subscription | software | Simple Icons `perplexity` (CC0) |
| Microsoft 365 | `brand:microsoft_365` | microsoft 365, office 365, microsoft | Subscription | software | initial on colour |
| Canva | `brand:canva` | canva | Subscription | software | initial on colour |
| Adobe | `brand:adobe` | adobe, creative cloud, photoshop | Subscription | software | initial on colour |
| Showmax | `brand:showmax` | showmax | Subscription | subscriptions | initial on colour |
| DStv | `brand:dstv` | dstv | Bill or subscription | subscriptions | initial on colour |
| Canal+ | `brand:canal_plus` | canal plus, canal | Bill or subscription | subscriptions | initial on colour |
| Starlink | `brand:starlink` | starlink | Bill or subscription | airtime | initial on colour |
| HBO Max | `brand:hbo_max` | hbo max, hbo | Subscription | subscriptions | Simple Icons `hbomax` (CC0) |
| Deezer | `brand:deezer` | deezer | Subscription | subscriptions | Simple Icons `deezer` (CC0) |
| Audiomack | `brand:audiomack` | audiomack | Subscription | subscriptions | Simple Icons `audiomack` (CC0) |
| Audible | `brand:audible` | audible | Subscription | subscriptions | Simple Icons `audible` (CC0) |
| Dropbox | `brand:dropbox` | dropbox | Subscription | software | Simple Icons `dropbox` (CC0) |
| Notion | `brand:notion` | notion | Subscription | software | Simple Icons `notion` (CC0) |
| GitHub | `brand:github` | github, copilot | Subscription | software | Simple Icons `github` (CC0) |
| Figma | `brand:figma` | figma | Subscription | software | Simple Icons `figma` (CC0) |
| Duolingo | `brand:duolingo` | duolingo | Subscription | education | Simple Icons `duolingo` (CC0) |
| LinkedIn | `brand:linkedin` | linkedin | Subscription | software | initial on colour |
| Zoom | `brand:zoom` | zoom | Subscription | software | Simple Icons `zoom` (CC0) |
| Xbox | `brand:xbox` | xbox, game pass | Subscription | entertainment | initial on colour |
| PlayStation Plus | `brand:playstation_plus` | playstation, ps plus | Subscription | entertainment | Simple Icons `playstation` (CC0) |

IDs are stored on plans: never change or reuse one.

## Bills and subscriptions

A planned payment is a **bill** (once or repeating, a fixed amount or an
estimate) or a **subscription** (always repeating). Planned income and loan
installments are neither. Both kinds use the same engine as before: To spend,
budgets, reminders and recurring detection see them as they saw planned
payments. An estimated amount counts as what's expected, as any planned amount
did.

Any repeating plan can now repeat every 1 to 99 weeks, months or years.
Quarterly is every 3 months. Insights' monthly recurring total divides by the
count, so a quarterly RWF 90,000 counts as RWF 30,000 a month.

Schema version 37 adds `payment_type`, `brand_id` and `amount_is_estimate` to
`planned_payments`, and `every` to `planned_schedules`. Nothing is rebuilt or
removed. Existing payments become bills; a repeating one whose whole name is,
or starts with, a known subscription becomes a subscription with its brand.
Amounts and history don't change. See the
[data model](./TUNGA-DATA-MODEL.md).
