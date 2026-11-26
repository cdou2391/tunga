# tunga launch video: script

30 seconds · 16:9 (Google Play, YouTube, landing page) and 9:16 (WhatsApp Status, Reels, TikTok). Both cuts tell the same story with the same voice track.

## Voiceover (English, 66 words)

| # | Starts | Max length | Line | On screen |
|---|---|---|---|---|
| 1 | 0:00.5 | 4.1 s | Mobile money, the bank, cash. It's hard to keep track. | Balances scattered, payment SMS piling up |
| 2 | 0:05.2 | 3.3 s | Meet tunga: all your money, finally in one place. | Logo, then Home with net worth |
| 3 | 0:09.2 | 3.5 s | It reads your payment messages, and records them for you. | Activity; an SMS becomes a recorded payment |
| 4 | 0:13.2 | 2.4 s | Send money, or scan a code to pay. | Pay; QR scan, "Paid RWF 8,000" |
| 5 | 0:16.4 | 2.5 s | See what's due, and catch what's late. | Month calendar dots, overdue banner |
| 6 | 0:19.6 | 2.1 s | Know what's left on every loan. | Loans; 25% repaid |
| 7 | 0:22.4 | 4.1 s | It stays on your phone, encrypted, with no account and no cloud. | Lock on a phone, three pills |
| 8 | 0:27.0 | 2.0 s | Get tunga on Google Play. | End card |

The scratch track uses Microsoft's Kenyan English neural voice (en-KE Chilemba). Replace it with a human recording before you publish.

## Kinyarwanda version

Record one file per line, cut tight (no leading silence, at most 0.4 s trailing). Each line must fit its **Max length**, so translate for meaning and rhythm, not word for word. If a line runs long, shorten the wording rather than speed up the read.

To swap in a recording:

1. Save the lines as `shared/assets/audio/vo1.wav` … `vo8.wav`. Keep the English files somewhere else.
2. If a line's length changes, update `VO` (start and duration) in `build.mjs`.
3. Update `CAPTIONS` in `build.mjs` with the Kinyarwanda text and timings.
4. Run `node build.mjs`, then render (see below).

On-screen labels that are part of the picture ("Recorded from SMS", "Encrypted", "No account", "No cloud", "1 payment overdue", the end-card tagline and button) also live in `build.mjs`.

## Rebuild and render

Needs Node and FFmpeg on PATH.

```bash
node build.mjs
cd landscape && npx hyperframes check && npx hyperframes render --quality delivery -o ../out/tunga-launch-16x9.mp4
cd vertical && npx hyperframes check && npx hyperframes render --quality delivery -o ../out/tunga-launch-9x16.mp4
```

The files in `out/` also had the poster frame (8.6 s) baked in as frame 0 and were normalised to -14 LUFS with FFmpeg.

## Rules followed

- No MTN, Airtel or bank logos or brand names. The MoMo logo, "MTN MoMo", "MoMo" and "eKash" in screenshots 01, 02 and 03 are covered with neutral "Mobile money", "Mobile", "Bank" and wallet icons.
- Made-up names, numbers and amounts only, in RWF with no decimals.
- The QR code is a made-up pattern and can't be scanned.
- "Get it on Google Play" is plain text. If you'd rather use Google's official badge, follow Google's badge guidelines.
- The music is "Happy Beats / Business Moves vol. 12" by ende.app, taken from the brag plugin. Check its licence before you publish.
