# Getting tunga onto Google Play

**Status:** Started 27 Nov 2026. Steps 1 to 4 done; step 5's video is made, to upload.
**Account:** personal developer account, so production needs a closed test with at least 12 testers opted in for 14 days in a row first.
**Decided:** Play signs tunga with the **same key** as the GitHub releases (`android/release.jks`, alias `ranga`), so the GitHub APK and the Play version update each other, and Shorebird patches reach both.

Do the steps in order. Each says who does it and when it's done.

## Tracker

| Step | What | Who | Status |
|---|---|---|---|
| 1 | Documents: privacy policy, listing, data safety, financial features, SMS declaration | Claude | Done |
| 2 | App changes for Play, released as 0.60.0 | Claude | Done |
| 3 | Publish the privacy policy | You | Done, apart from the old-address redirect |
| 4 | Screenshots and feature graphic | Claude | Done |
| 5 | SMS declaration video | Claude made it, you upload it | Made: upload to YouTube, unlisted |
| 6 | Create the app in Play Console, with the existing signing key | You, Claude for the key export | To do |
| 7 | Store listing and App content forms | You | To do |
| 8 | Internal testing | You and Claude | To do |
| 9 | Closed testing: 12+ testers, 14 days | You | To do |
| 10 | Apply for production and roll out | You | To do |
| 11 | After launch | Both | To do |

## Step 1 — Documents (done)

All in `playstore/`:

- `privacy-policy.md`: adds place names (coordinates sent to the phone's geocoding service), MoMo service notices, budgets and goals, and moves the address to `/tunga/privacy-policy`.
- `store-listing.md`: listing text with Budgets, To spend, Goals, nearby merchants and automatic categories; App access, ads, content rating and target audience answers. "MoMo" is out of the app name (MTN's trademark), with an "isn't affiliated" line in the description.
- `data-safety.md`: the Data safety form, question by question.
- `financial-features.md`: the Financial features declaration.
- `sms-declaration.md`: the SMS and Call Log form, corrected for MoMo service notices, with the video script.

Contact email: **info@corecrest.tech** (listing, policy, and About in step 2). App name approved: "tunga: Budget & money tracker". Policy effective 27 November 2026.

## Step 2 — App changes for Play (0.60.0, done)

1. Privacy policy link → `https://tunga.corecrest.tech/privacy-policy/` (`lib/profile/web_links.dart`; Android now also opens tunga.corecrest.tech pages).
2. The stronger SMS disclosure on the onboarding sender screen (wording in `sms-declaration.md`). Google rejects SMS apps whose disclosure doesn't say what's read and why before the prompt.
3. Check every permission prompt has an explanation before it. Checked: SMS has the onboarding disclosure; notifications, calls, camera and location are asked only when you turn on a reminder, pay, scan a QR code or turn on merchant places; contacts use Android's picker, which needs no permission.
4. Contact email, info@corecrest.tech, in More → About tunga.
5. Release 0.60.0 the usual way (Shorebird release, GitHub release). The Play upload in step 8 is a later version built the same way.

**Done when:** 0.60.0 is installed on your phone and you've checked onboarding on a fresh install.

## Step 3 — Publish the privacy policy (you, done)

1. Published at `https://tunga.corecrest.tech/privacy-policy/` (from `~/projects/tunga-website`, on Netlify).
2. Redirect `https://corecrest.tech/ranga/privacy-policy` to it, because versions up to 0.59.0 open the old address.
3. Open both on a phone. Play checks that the page loads, isn't a PDF, and names the app and developer.

**Done when:** both addresses show the new policy. The new one is live. **Still to do:** on 27 Nov the old address showed the CoreCrest home page rather than redirecting; add a 301 there on the corecrest.tech site.

## Step 4 — Screenshots and feature graphic (Claude)

1. Regenerate the screenshots with `playstore/screenshots_test.dart`, adding To spend, Budgets and Goals, with made-up data.
2. Pick the 8 listed in `store-listing.md`, at 1080×1920, with a short caption on each.
3. Make the 1024×500 feature graphic from the brand assets: wordmark, a phone showing Home, the green accent, no transparency.

**Done when:** you've approved the 8 screenshots and the graphic.

## Step 5 — SMS declaration video (you)

Recorded on 0.60.2 on a wiped emulator (Kigali time, made-up texts), by adb: intro, the disclosure, Android's SMS prompt, an account found in an earlier text, a new M-Money payment text recorded with its balance, its details, and Read Messages with Bank of Kigali turned off and on. 1 min 51 s, `~/projects/motion-studio/dist/tunga-sms-declaration.mp4`. Record what `sms-declaration.md` → Video describes. Keep it under 2 minutes, with no real balances or numbers. Upload it unlisted to YouTube, or to Drive shared as "anyone with the link".

**Done when:** you have a link that opens in a private browser window.

## Step 6 — Create the app with the existing signing key (you, Claude for the export)

1. Play Console → **Create app**: name "tunga: Budget & money tracker", default language English (United States) or English (United Kingdom), App, Free. Accept the declarations.
2. Go to **Test and release → App integrity → App signing**. Choose **Use a different key** (or "Export and upload a key from Java keystore"), then the option that uses **PEPK**.
3. Download `pepk.jar` and the **encryption public key** Play shows. Claude runs PEPK here, where the keystore is:
   ```
   java -jar pepk.jar --keystore=android/release.jks --alias=ranga \
     --output=tunga-signing-key.zip --include-cert --rsa-aes-encryption \
     --encryption-key-path=<encryption_public_key.pem>
   ```
   It asks for the keystore and key passwords (in `android/key.properties`). The zip is encrypted for Google, so only Play can open it.
4. Upload `tunga-signing-key.zip`. **Upload key:** use the same key to start with (Play then accepts AABs signed as they are today). A separate upload key can be added later from the same page.
5. Delete the zip once Play accepts it. Don't commit it.

**Check:** the SHA-256 certificate fingerprint on the App signing page matches the one in the GitHub APK (`apksigner verify --print-certs`). If they differ, stop: the Play version wouldn't update the GitHub one.

**Done when:** App signing shows your key as the app signing key.

**Do this before uploading any AAB.** Once Play has generated its own key for the app, it can't be swapped for yours.

## Step 7 — Store listing and App content (you)

From the files in step 1:

1. **Main store listing:** name, short and full descriptions, icon, feature graphic, 8 screenshots, category Finance, contact email, website, privacy policy.
2. **Policy → App content**, every item until all are green:
   - Privacy policy (step 3's address)
   - App access (`store-listing.md`)
   - Ads: none
   - Content rating (`store-listing.md`)
   - Target audience: 18+
   - Data safety (`data-safety.md`)
   - Financial features (`financial-features.md`)
   - Government, news and health apps: no
3. **Sensitive permissions → SMS and Call Log** (`sms-declaration.md`, with step 5's video). This form only appears once an AAB with READ_SMS is uploaded, so finish it in step 8.
4. **Countries:** Rwanda only to start. tunga's texts and USSD codes only work there, and fewer countries means a simpler review.

**Done when:** the Dashboard shows the store listing and App content set up, apart from the SMS form.

## Step 8 — Internal testing (you and Claude)

1. Claude builds the release with `shorebird release android` (the AAB Shorebird makes, never a plain `flutter build`), so Shorebird patches work on Play installs.
2. You upload the AAB to **Internal testing**, with yourself as a tester.
3. Complete the **SMS and Call Log** declaration with the video. Play reviews it with the release.
4. Install from the internal testing link on your phone over the GitHub version. **It should update in place, with your data.** If Play refuses because of a signature mismatch, stop: step 6 went wrong.

**Done when:** tunga from Play is on your phone, updated over the GitHub install, and the SMS declaration is accepted (or Play has asked questions we can answer).

## Step 9 — Closed testing, 14 days (you)

1. Make a **Closed testing** track with the same AAB. Add testers by email list or a Google Group. **Invite at least 15**, so dropping below 12 doesn't restart the count.
2. Each tester opens the opt-in link, accepts, and installs from Play. The 14 days count from the day 12 are opted in, and they must stay opted in all 14 days.
3. Ask testers to use it for real, especially with MoMo texts, and to send feedback. Google asks about this in step 10.
4. Ship one or two updates during the test (to closed testing, via Shorebird release), so there's something to say about what changed.
5. Keep notes: who tested, what they found, what you changed.

**Done when:** Play Console says you can apply for production.

## Step 10 — Production (you)

1. **Apply for production** and answer Google's questions: how the test went, what feedback changed, why it's ready. Use step 9's notes.
2. After approval, release the AAB to **Production**, Rwanda, with a **staged rollout** (say 20%, then 50%, then 100% over a few days).
3. Review can take a week or more, longer with SMS permissions. If Play rejects or asks something, bring the message here and we'll answer it.

**Done when:** tunga is live on Play.

## Step 11 — After launch

- The website gets a Google Play badge (`marketing/website/WEBSITE-BRIEF.md`). GitHub releases can continue for people without Play.
- Every release goes to both: the Shorebird AAB to Play, and the APK to GitHub. Dart-only fixes can go out as Shorebird patches to both, once the patch key is on this machine or Actions works again.
- Update `data-safety.md` and the policy before shipping anything that sends new data off the phone.
- Answer Play reviews and keep an eye on Android vitals.
