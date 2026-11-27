#!/usr/bin/env bash
# Makes the Play Store images in playstore/graphics from playstore/screenshots:
#   bash playstore/graphics/make.sh
# Run playstore/screenshots_test.dart first. Needs Google Chrome.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
out=$root/playstore/graphics
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

font="$root/assets/fonts/SpaceGrotesk-Variable.ttf"
inter="$root/assets/fonts/Inter-Variable.ttf"
style="
@font-face{font-family:'Space Grotesk';src:url('file://$font')}
@font-face{font-family:Inter;src:url('file://$inter')}
*{margin:0;box-sizing:border-box}
html,body{background:#0B3B2A;overflow:hidden}
"

render() { # html file, png, width, height
  google-chrome --headless=new --disable-gpu --hide-scrollbars \
    --allow-file-access-from-files --force-device-scale-factor=1 \
    --default-background-color=0B3B2AFF \
    --window-size="$3,$4" --screenshot="$2" "file://$1" >/dev/null 2>&1
}

# A phone screenshot under a caption, 1080 × 1920.
shot() { # number, screenshot name, caption
  cat >"$work/$1.html" <<HTML
<!doctype html><meta charset=utf-8><style>$style
body{width:1080px;height:1920px;display:flex;flex-direction:column;align-items:center}
h1{font:600 76px/1.08 'Space Grotesk';color:#FAF8F3;letter-spacing:-1.5px;
  text-align:center;text-wrap:balance;padding:100px 90px 0;height:360px}
img{width:770px;border-radius:54px;border:10px solid #164E39;
  box-shadow:0 30px 80px rgba(0,0,0,.35)}
</style><h1>$3</h1>
<img src="file://$root/playstore/screenshots/$2.png">
HTML
  render "$work/$1.html" "$out/$1.png" 1080 1920
}

shot 01-home 01-home "Every account, up to date on its own"
shot 02-tracks-itself onboarding-2-tracks-itself "Recorded from your payment texts"
shot 03-pay 03-pay "Pay merchants, send money, buy airtime"
shot 04-to-spend 15-to-spend "Know what's safe to spend"
shot 05-budgets 16-budgets "Budgets that follow your spending"
shot 06-month 13-insights "See where it went"
shot 07-planned 04-planned-payments "Never miss rent or school fees"
shot 08-goals 17-goals "Save up for what matters"
# Alternatives, if one of the above is swapped.
shot alt-activity 02-activity "Every payment, recorded for you"
shot alt-senders onboarding-4-senders "You choose which texts tunga reads"
shot alt-loans 09-loans "Loans, and what's left to repay"

# The feature graphic, 1024 × 500, with no transparency.
cat >"$work/feature.html" <<HTML
<!doctype html><meta charset=utf-8><style>$style
body{width:1024px;height:500px;position:relative}
.text{position:absolute;left:72px;top:0;bottom:0;width:520px;display:flex;
  flex-direction:column;justify-content:center}
.mark{width:250px;margin-bottom:34px}
h1{font:600 50px/1.08 'Space Grotesk';color:#FAF8F3;letter-spacing:-1px;text-wrap:balance}
p{font:400 22px/1.4 Inter;color:#B9D3C4;margin-top:18px;max-width:440px}
.phone{position:absolute;right:70px;top:46px;width:300px;border-radius:30px;
  border:7px solid #164E39;box-shadow:0 24px 60px rgba(0,0,0,.4)}
</style>
<div class=text>
  <img class=mark src="file://$root/assets/brand/tunga-wordmark-light.svg">
  <h1>Your money, tracked from your texts</h1>
  <p>Budgets, payments and what's safe to spend, all on your phone.</p>
</div>
<img class=phone src="file://$root/playstore/screenshots/01-home.png">
HTML
render "$work/feature.html" "$out/feature-graphic.png" 1024 500
ls -la "$out"/*.png
