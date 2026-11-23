// Builds the two Hyperframes compositions (16:9 and 9:16) from one storyboard.
// Usage: node build.mjs   → writes landscape/ and vertical/
import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";

const here = path.dirname(fileURLToPath(import.meta.url));

// ---------- Timing (seconds). Voiceover lines are placed at these starts. ----------
const DURATION = 30;
const VO = [
  { start: 0.5, dur: 4.12 },
  { start: 5.2, dur: 3.26 },
  { start: 9.2, dur: 3.48 },
  { start: 13.2, dur: 2.38 },
  { start: 16.4, dur: 2.53 },
  { start: 19.6, dur: 2.08 },
  { start: 22.4, dur: 4.09 },
  { start: 27.0, dur: 2.02 },
];
// Burned-in captions, split at the voice's own pauses.
const CAPTIONS = [
  [0.45, 2.85, "Mobile money, the bank, cash."],
  [2.9, 4.7, "It’s hard to keep track."],
  [5.15, 5.95, "Meet Ranga."],
  [5.95, 8.6, "All your money, finally in one place."],
  [9.15, 10.75, "It reads your payment messages,"],
  [10.75, 12.75, "and records them for you."],
  [13.15, 15.75, "Send money, or scan a code to pay."],
  [16.35, 19.05, "See what’s due, and catch what’s late."],
  [19.55, 21.85, "Know what’s left on every loan."],
  [22.35, 26.6, "It stays on your phone, encrypted, with no account and no cloud."],
  // 27.0 "Get Ranga on Google Play." is shown by the end card itself.
];

// ---------- Geometry per format ----------
const FORMATS = {
  landscape: {
    W: 1920, H: 1080,
    phone: { sw: 404, cx: 1290, cy: 484 },
    callout: { cx: 610, cy: 470, w: 660 },
    cap: { y: 990, size: 46, maxW: 1500, cx: 960 },
    // Problem scene: scattered balances and the SMS pile
    cards: [
      { x: 330, y: 300, r: -5 },
      { x: 1600, y: 250, r: 4 },
      { x: 400, y: 760, r: 3 },
    ],
    sms: { x: 1010, y: 214, w: 600, step: 122, items: [0, 1, 2, 3, 4] },
    logo: { y: 470, icon: 190, word: 360 },
    lock: { cx: 960, cy: 400, pillsY: 700 },
    end: { iconY: 300, icon: 168, wordY: 520, word: 380, tagY: 650, tag: 50, btnY: 770 },
    sizes: { card: 450, scan: 330 },
  },
  vertical: {
    W: 1080, H: 1920,
    phone: { sw: 384, cx: 480, cy: 884 },
    callout: { cx: 450, cy: 0, w: 660, bottom: 1238 },
    cap: { top: 300, size: 52, maxW: 720, cx: 480 },
    cards: [
      { x: 350, y: 520, r: -5 },
      { x: 640, y: 640, r: 4 },
      { x: 370, y: 762, r: 3 },
    ],
    sms: { x: 470, y: 828, w: 600, step: 104, items: [0, 2, 3, 4] },
    logo: { y: 760, icon: 230, word: 440, cx: 480 },
    lock: { cx: 480, cy: 690, pillsY: 880, pillsCx: 450, scale: 0.72 },
    end: { iconY: 470, icon: 200, wordY: 680, word: 420, tagY: 772, tag: 54, btnY: 930, tagW: 600, cx: 480 },
    sizes: { card: 440, scan: 300 },
  },
};

// ---------- Small icons ----------
const ICON = {
  phone: (c = "#006747") => `<svg viewBox="0 0 24 24"><rect x="6.5" y="2.5" width="11" height="19" rx="2.6" fill="none" stroke="${c}" stroke-width="1.9"/><circle cx="12" cy="18.1" r="1.05" fill="${c}"/></svg>`,
  bank: (c = "#006747") => `<svg viewBox="0 0 24 24"><path d="M3.5 9.2 12 4.5l8.5 4.7" fill="none" stroke="${c}" stroke-width="1.9" stroke-linejoin="round"/><path d="M6 10.5v6.5M10 10.5v6.5M14 10.5v6.5M18 10.5v6.5M3.5 19.5h17" fill="none" stroke="${c}" stroke-width="1.9" stroke-linecap="round"/></svg>`,
  cash: (c = "#006747") => `<svg viewBox="0 0 24 24"><rect x="2.5" y="6" width="16" height="10" rx="2" fill="none" stroke="${c}" stroke-width="1.9"/><circle cx="10.5" cy="11" r="2.4" fill="none" stroke="${c}" stroke-width="1.9"/><path d="M21.5 9v9.5H7" fill="none" stroke="${c}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  food: (c = "#006747") => `<svg viewBox="0 0 24 24"><path d="M6 3v7.5a2 2 0 0 0 2 2V21M10 3v7.5a2 2 0 0 1-2 2M8 3v6M17 21V3c-2.2 1.2-3.4 3.6-3.4 7v3.5H17" fill="none" stroke="${c}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  check: (c = "#FFFFFF") => `<svg viewBox="0 0 24 24"><path d="M5.5 12.5l4.2 4.2 8.8-9.4" fill="none" stroke="${c}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  msg: (c = "#006747") => `<svg viewBox="0 0 24 24"><path d="M4 5.5h16v10.5H9.5L5.5 19.5V16H4z" fill="none" stroke="${c}" stroke-width="1.9" stroke-linejoin="round"/></svg>`,
};

// A made-up QR-like pattern: deterministic, not scannable.
function qrSvg(size) {
  const n = 25;
  let seed = 7;
  const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
  const finder = (x, y) =>
    `<rect x="${x}" y="${y}" width="7" height="7" fill="#0E1F17"/><rect x="${x + 1}" y="${y + 1}" width="5" height="5" fill="#fff"/><rect x="${x + 2}" y="${y + 2}" width="3" height="3" fill="#0E1F17"/>`;
  const inFinder = (x, y) => (x < 8 && y < 8) || (x > n - 9 && y < 8) || (x < 8 && y > n - 9);
  let cells = "";
  for (let y = 0; y < n; y++)
    for (let x = 0; x < n; x++)
      if (!inFinder(x, y) && rnd() > 0.52) cells += `<rect x="${x}" y="${y}" width="1.02" height="1.02" fill="#0E1F17"/>`;
  return `<svg viewBox="-2 -2 ${n + 4} ${n + 4}" width="${size}" height="${size}"><rect x="-2" y="-2" width="${n + 4}" height="${n + 4}" rx="2" fill="#fff"/>${cells}${finder(0, 0)}${finder(n - 7, 0)}${finder(0, n - 7)}</svg>`;
}

// Patches that cover third-party names and logos inside the screenshots (native 1080×2160 px).
const tile = (x, y, s, r) =>
  `<div class="patch tile" style="left:${x}px;top:${y}px;width:${s}px;height:${s}px;border-radius:${r}px">${ICON.phone()}</div>`;
const patchBox = (x, y, w, h, bg, inner) =>
  `<div class="patch" style="left:${x}px;top:${y}px;width:${w}px;height:${h}px;background:${bg}">${inner}</div>`;
const CARD = "#F1EFEA", PAGE = "#FAF9F6";
const SCREENS = {
  home: {
    src: "01-home.png",
    patches: [
      tile(96, 1181, 113, 26),
      patchBox(236, 1170, 400, 120, CARD,
        `<div class="pt-title" style="top:10px">Mobile money</div><div class="pt-sub" style="top:62px">Main wallet</div>`),
    ],
  },
  activity: {
    src: "02-activity.png",
    patches: [patchBox(190, 1888, 540, 64, PAGE, `<div class="pt-row" style="top:6px">Current account to wallet</div>`)],
  },
  pay: {
    src: "03-pay.png",
    patches: [
      patchBox(158, 343, 270, 62, CARD, `<div class="pt-row" style="top:9px">Mobile</div>`),
      patchBox(648, 343, 270, 62, CARD, `<div class="pt-row" style="top:9px">Bank</div>`),
      tile(99, 493, 92, 22),
      patchBox(220, 532, 400, 60, CARD, `<div class="pt-title" style="top:4px">Mobile money</div>`),
      patchBox(220, 730, 500, 94, CARD,
        `<div class="pt-sub" style="top:4px">Mobile money</div><div class="pt-sub" style="top:50px">+250 780 000 001</div>`),
    ],
  },
  planned: { src: "07-planned-month.png", patches: [] },
  loans: { src: "09-loans.png", patches: [] },
};
// Due-day dots in 07-planned-month.png (native px). The amber one is the overdue payment.
const DOTS = [
  { x: 953, y: 838, amber: true },
  { x: 816, y: 975 },
  { x: 678, y: 1111 },
  { x: 264, y: 1248 },
];

function html(fmt) {
  const F = FORMATS[fmt];
  const { W, H } = F;
  const sw = F.phone.sw, bz = Math.round(sw * 0.034);
  const pw = sw + bz * 2, ph = sw * 2 + bz * 2;
  const scale = sw / 1080;
  const px = F.phone.cx - pw / 2, py = F.phone.cy - ph / 2;
  const co = F.callout;
  const cardW = F.sizes.card;

  const screens = Object.entries(SCREENS)
    .map(([id, s]) => `<div class="layer" id="scr-${id}" data-layout-ignore><img src="assets/screens/${s.src}" alt="">${s.patches.join("")}${
      id === "planned" ? DOTS.map((d, i) => `<div class="ring${d.amber ? " amber" : ""}" id="ring${i}" style="left:${d.x - 55}px;top:${d.y - 55}px"></div>`).join("") : ""
    }</div>`)
    .join("");

  const balance = [
    { icon: ICON.phone(), label: "Mobile money", amt: "RWF 225,500" },
    { icon: ICON.bank(), label: "Bank", amt: "RWF 3,010,000" },
    { icon: ICON.cash(), label: "Cash", amt: "RWF 45,000" },
  ];
  const cards = balance
    .map((b, i) => {
      const c = F.cards[i];
      return `<div class="bcard" id="bcard${i}" style="left:${c.x - cardW / 2}px;top:${c.y - 60}px;width:${cardW}px;--r:${c.r}deg"><div class="tile-ic">${b.icon}</div><div><div class="b-label">${b.label}</div><div class="b-amt">${b.amt}</div></div></div>`;
    })
    .join("");

  const SMS = [
    "You sent RWF 15,000 to Aline M.",
    "RWF 12,500 paid to Kigali Fresh Market.",
    "You received RWF 50,000 from Eric N.",
    "RWF 2,000 paid for a moto ride.",
    "Airtime bought: RWF 1,000.",
  ];
  const sms = F.sms.items.map((k, i) => {
    const t = SMS[k];
    const s = F.sms;
    const r = [-2, 1.5, -1, 2, -1.5][i];
    const dx = [0, 26, -18, 14, -8][i];
    return `<div class="sms" id="sms${i}" style="left:${s.x - s.w / 2 + dx}px;top:${s.y + i * s.step}px;width:${s.w}px;--r:${r}deg"><div class="sms-head"><span class="sms-ic">${ICON.msg()}</span>Messages · now</div><div class="sms-text">${t}</div></div>`;
  }).join("");

  const captions = CAPTIONS.map(
    ([, , t], i) => `<div class="cap" id="cap${i}">${t}</div>`
  ).join("");

  const vo = VO.map(
    (v, i) => `<audio id="vo${i + 1}" data-start="${v.start}" data-duration="${v.dur}" data-track-index="${3 + i}" data-volume="1" src="assets/audio/vo${i + 1}.wav"></audio>`
  ).join("\n    ");

  const hills = (cls, colors) => `<svg data-layout-allow-overflow class="hills ${cls}" viewBox="0 0 1920 400" preserveAspectRatio="none">
      <path class="h1" fill="${colors[0]}" d="M0,190 C220,120 420,150 640,170 C900,195 1080,110 1320,120 C1560,130 1740,180 1920,150 L1920,400 L0,400 Z"/>
      <path class="h2" fill="${colors[1]}" d="M0,262 C260,212 520,242 760,232 C1000,222 1180,172 1440,202 C1660,227 1800,242 1920,222 L1920,400 L0,400 Z"/>
      <path class="h3" fill="${colors[2]}" d="M0,332 C300,292 560,322 860,312 C1160,302 1380,272 1640,302 C1780,317 1860,322 1920,312 L1920,400 L0,400 Z"/>
    </svg>`;

  const E = F.end;
  const L = F.logo;
  const hillsH = fmt === "landscape" ? 330 : 420;

  return `<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=${W}, height=${H}" />
    <script src="https://cdn.jsdelivr.net/npm/gsap@3.15.0/dist/gsap.min.js"></script>
    <style>
      @font-face { font-family: "Space Grotesk"; src: url("assets/fonts/SpaceGrotesk-Variable.ttf") format("truetype"); font-weight: 300 700; }
      @font-face { font-family: "Inter"; src: url("assets/fonts/Inter-Variable.ttf") format("truetype"); font-weight: 100 900; }
      :root {
        --evergreen: #006747; --deep: #073D2C; --paper: #FAF9F6; --ink: #0E1F17; --muted: #5B635D;
        --positive: #107048; --amber: #6B4A0B; --cream: #FAF8F3;
      }
      * { margin: 0; padding: 0; box-sizing: border-box; }
      html, body { width: ${W}px; height: ${H}px; overflow: hidden; background: var(--paper); }
      #root { position: relative; width: ${W}px; height: ${H}px; overflow: hidden; font-family: "Inter", sans-serif; color: var(--ink); background: var(--paper); }
      .abs { position: absolute; }
      .full { position: absolute; left: 0; top: 0; width: ${W}px; height: ${H}px; }

      /* Light and land */
      #warm { background: linear-gradient(180deg, #F2E1C2 0%, #F7ECDA 46%, rgba(250,249,246,0) 100%); }
      #sun { background: radial-gradient(circle at ${fmt === "landscape" ? "80% 14%" : "78% 10%"}, rgba(239,186,104,0.42) 0%, rgba(239,186,104,0.12) 26%, rgba(239,186,104,0) 52%); }
      #glow { background: radial-gradient(circle at ${fmt === "landscape" ? "84% 8%" : "80% 6%"}, rgba(240,200,140,0.20) 0%, rgba(240,200,140,0) 45%); }
      .hills { position: absolute; left: -80px; bottom: 0; width: ${W + 160}px; height: ${hillsH}px; }

      /* Phone */
      #phone { position: absolute; left: ${px}px; top: ${py}px; width: ${pw}px; height: ${ph}px; border-radius: ${Math.round(sw * 0.15)}px;
        background: #16211C; padding: ${bz}px; box-shadow: 0 40px 80px rgba(7,61,44,0.22), 0 10px 24px rgba(7,61,44,0.14), inset 0 0 0 2px #2B3A33; }
      #screen { position: relative; width: ${sw}px; height: ${sw * 2}px; border-radius: ${Math.round(sw * 0.12)}px; overflow: hidden; background: var(--paper); }
      #screens { position: absolute; left: 0; top: 0; width: 1080px; height: 2160px; transform: scale(${scale}); transform-origin: 0 0; }
      .layer { position: absolute; left: 0; top: 0; width: 1080px; height: 2160px; background: var(--paper); opacity: 0; }
      .layer img { display: block; width: 1080px; height: 2160px; }
      .patch { position: absolute; }
      .patch.tile { background: #E3EFE7; display: flex; align-items: center; justify-content: center; }
      .patch.tile svg { width: 52%; height: 52%; }
      .pt-title, .pt-sub, .pt-row { position: absolute; left: 6px; white-space: nowrap; }
      .pt-title { font-family: "Space Grotesk"; font-weight: 600; font-size: 40px; color: #15211B; letter-spacing: -0.01em; }
      .pt-sub { font-size: 31px; color: #646B65; }
      .pt-row { font-size: 37px; font-weight: 500; color: #15211B; }
      .ring { position: absolute; width: 110px; height: 110px; border-radius: 50%; border: 6px solid var(--evergreen); opacity: 0; }
      .ring.amber { border-color: #B07A1A; }

      /* Cards and messages */
      .bcard { position: absolute; display: flex; align-items: center; gap: 22px; padding: 26px 30px; background: #fff; border-radius: 30px;
        box-shadow: 0 22px 48px rgba(7,61,44,0.13), 0 4px 10px rgba(7,61,44,0.06); transform: rotate(var(--r)); opacity: 0; }
      .tile-ic { flex: none; width: 66px; height: 66px; border-radius: 20px; background: #E3EFE7; display: flex; align-items: center; justify-content: center; }
      .tile-ic svg { width: 36px; height: 36px; }
      .b-label { font-size: 28px; font-weight: 500; color: var(--muted); }
      .b-amt { white-space: nowrap; font-family: "Space Grotesk"; font-weight: 600; font-size: 40px; color: var(--ink); letter-spacing: -0.01em; margin-top: 2px; }
      .sms { position: absolute; padding: 20px 26px 22px; background: rgba(255,255,255,0.96); border-radius: 24px;
        box-shadow: 0 18px 40px rgba(7,61,44,0.12), 0 2px 6px rgba(7,61,44,0.06); transform: rotate(var(--r)); opacity: 0; }
      .sms-head { display: flex; align-items: center; gap: 10px; font-size: 28px; font-weight: 600; color: #6E766F; letter-spacing: 0.02em; }
      .sms-ic { width: 30px; height: 30px; } .sms-ic svg { width: 30px; height: 30px; display: block; }
      ${fmt === "vertical" ? ".sms { padding: 14px 22px 16px !important; }" : ""}
      .sms-text { margin-top: ${fmt === "vertical" ? 4 : 8}px; font-size: 28px; line-height: 1.3; color: #17221D; white-space: nowrap; }

      /* Callouts */
      .callout { position: absolute; left: ${co.cx - co.w / 2}px; width: ${co.w}px; opacity: 0; }
      ${co.bottom ? `.callout { top: auto !important; bottom: ${H - co.bottom}px; }` : ""}
      .panel { background: #fff; border-radius: 32px; padding: 34px 38px; box-shadow: 0 28px 60px rgba(7,61,44,0.14), 0 4px 12px rgba(7,61,44,0.06); }
      .row { display: flex; align-items: center; gap: 20px; padding: 14px 0; }
      .row .tile-ic { width: 56px; height: 56px; border-radius: 17px; } .row .tile-ic svg { width: 30px; height: 30px; }
      .row .lbl { flex: 1; font-size: 28px; font-weight: 500; color: #2A352F; }
      .row .amt { font-family: "Space Grotesk"; font-size: 30px; font-weight: 600; color: var(--ink); }
      .row .amt.neg { color: #8A3B1E; }
      .rule { height: 2px; background: #ECEAE4; margin: 12px 0 18px; }
      .kicker { font-size: 28px; font-weight: 600; letter-spacing: 0.12em; color: var(--muted); }
      .big { display: flex; align-items: flex-start; gap: 12px; margin-top: 6px; }
      .big .cur { font-family: "Space Grotesk"; font-weight: 600; font-size: 30px; color: var(--evergreen); margin-top: 12px; }
      .big .num { font-family: "Space Grotesk"; font-weight: 600; font-size: 76px; letter-spacing: -0.03em; color: var(--ink); line-height: 1; }
      .tx { display: flex; align-items: center; gap: 18px; }
      .panel { padding: ${fmt === "vertical" ? "30px 32px" : "34px 38px"}; }
      .tx .tile-ic { width: 72px; height: 72px; } .tx .tile-ic svg { width: 38px; height: 38px; }
      .tx .t1 { font-size: 30px; font-weight: 600; color: var(--ink); white-space: nowrap; }
      .tx .t2 { font-size: 28px; color: var(--muted); margin-top: 4px; }
      .tx .amt { margin-left: auto; font-family: "Space Grotesk"; font-weight: 600; font-size: 34px; color: var(--ink); white-space: nowrap; }
      .tag { display: inline-flex; align-items: center; gap: 10px; margin-top: 22px; padding: 10px 18px 10px 12px; border-radius: 999px; background: #E3EFE7; color: var(--evergreen); font-size: 28px; font-weight: 600; }
      .tag i { width: 30px; height: 30px; border-radius: 50%; background: var(--evergreen); display: flex; } .tag i svg { width: 30px; height: 30px; }
      .scanner { position: relative; margin: 0 auto; width: ${F.sizes.scan + 80}px; height: ${F.sizes.scan + 80}px; border-radius: 36px; background: #13241C; display: flex; align-items: center; justify-content: center; overflow: hidden;
        box-shadow: 0 28px 60px rgba(7,61,44,0.22); }
      .bracket { position: absolute; width: 64px; height: 64px; border: 6px solid var(--cream); }
      .bracket.tl { left: 22px; top: 22px; border-right: 0; border-bottom: 0; border-radius: 18px 0 0 0; }
      .bracket.tr { right: 22px; top: 22px; border-left: 0; border-bottom: 0; border-radius: 0 18px 0 0; }
      .bracket.bl { left: 22px; bottom: 22px; border-right: 0; border-top: 0; border-radius: 0 0 0 18px; }
      .bracket.br { right: 22px; bottom: 22px; border-left: 0; border-top: 0; border-radius: 0 0 18px 0; }
      #scanline { position: absolute; left: 40px; right: 40px; top: 40px; height: 4px; border-radius: 2px; background: #94F5A0; box-shadow: 0 0 18px 4px rgba(148,245,160,0.55); }
      .paid { margin: 26px auto 0; width: max-content; display: flex; align-items: center; gap: 16px; padding: 18px 28px 18px 18px; border-radius: 999px; background: #fff; box-shadow: 0 18px 40px rgba(7,61,44,0.14); }
      .paid i { width: 46px; height: 46px; border-radius: 50%; background: var(--evergreen); display: flex; } .paid i svg { width: 46px; height: 46px; }
      .paid .p1 { font-size: 28px; font-weight: 600; color: var(--ink); } .paid .p2 { font-size: 28px; color: var(--muted); }
      .overdue { display: flex; align-items: center; gap: 22px; padding: 30px 34px; border-radius: 32px; background: #FCF0DC; box-shadow: 0 24px 50px rgba(107,74,11,0.16); }
      .overdue .bang { flex: none; width: 70px; height: 70px; border-radius: 50%; background: #EEDCBC; color: var(--amber); font-family: "Space Grotesk"; font-weight: 700; font-size: 38px; display: flex; align-items: center; justify-content: center; }
      .overdue .o1 { font-family: "Space Grotesk"; font-size: 36px; font-weight: 600; color: var(--amber); }
      .overdue .o2 { font-size: 28px; color: var(--amber); margin-top: 4px; opacity: 0.9; }
      .overdue .rev { margin-left: auto; font-size: 30px; font-weight: 600; color: var(--amber); white-space: nowrap; }
      .bar { position: relative; height: 18px; border-radius: 9px; background: #E8E6E0; margin: 30px 0 18px; overflow: hidden; }
      #barfill { position: absolute; left: 0; top: 0; bottom: 0; width: 25%; border-radius: 9px; background: var(--evergreen); transform-origin: 0 50%; }
      .split { display: flex; justify-content: space-between; font-size: 28px; color: var(--muted); }
      .split b { display: block; font-family: "Space Grotesk"; font-size: 32px; font-weight: 600; color: var(--ink); margin-top: 4px; }
      .split .r { text-align: right; }

      /* Logo */
      #logo { position: absolute; left: ${(L.cx ?? W / 2) - W / 2}px; width: ${W}px; top: ${L.y - L.icon / 2 - 40}px; display: flex; flex-direction: column; align-items: center; gap: ${Math.round(L.icon * 0.22)}px; }
      #logo-icon { width: ${L.icon}px; height: ${L.icon}px; opacity: 0; filter: drop-shadow(0 24px 40px rgba(7,61,44,0.25)); }
      #logo-word { width: ${L.word}px; opacity: 0; }

      /* Privacy */
      #night { background: radial-gradient(circle at 50% 30%, #0E5139 0%, #073D2C 60%); opacity: 0; }
      #lockphone { position: absolute; left: ${F.lock.cx - 110 * (F.lock.scale ?? 1)}px; top: ${F.lock.cy - 210 * (F.lock.scale ?? 1)}px; width: ${220 * (F.lock.scale ?? 1)}px; height: ${420 * (F.lock.scale ?? 1)}px; opacity: 0; }
      .pills { position: absolute; left: ${(F.lock.pillsCx ?? F.lock.cx) - W / 2}px; width: ${W}px; top: ${F.lock.pillsY}px; display: flex; justify-content: center; gap: 22px; }
      .pill { padding: 16px 30px; border-radius: 999px; border: 2px solid rgba(250,248,243,0.32); color: var(--cream); font-size: 32px; font-weight: 500; opacity: 0; }

      /* End card */
      #end-icon { position: absolute; left: ${(E.cx ?? W / 2) - E.icon / 2}px; top: ${E.iconY - E.icon / 2}px; width: ${E.icon}px; height: ${E.icon}px; opacity: 0; filter: drop-shadow(0 24px 40px rgba(7,61,44,0.22)); }
      #end-word { position: absolute; left: ${(E.cx ?? W / 2) - E.word / 2}px; top: ${E.wordY - E.word * 0.14}px; width: ${E.word}px; opacity: 0; }
      #end-tag { position: absolute; left: ${E.tagW ? (E.cx ?? W / 2) - E.tagW / 2 : 60}px; width: ${E.tagW ?? W - 120}px; top: ${E.tagY}px; text-align: center; font-family: "Space Grotesk"; font-weight: 500; font-size: ${E.tag}px; letter-spacing: -0.015em; color: var(--deep); line-height: 1.15; opacity: 0; }
      #end-btn { position: absolute; left: ${(E.cx ?? W / 2) - W / 2}px; width: ${W}px; top: ${E.btnY}px; display: flex; justify-content: center; opacity: 0; }
      #end-btn span { padding: 22px 44px; border-radius: 999px; background: var(--deep); color: var(--paper); font-size: 32px; font-weight: 600; letter-spacing: 0.005em; box-shadow: 0 18px 40px rgba(7,61,44,0.25); }

      /* Captions */
      .cap { position: absolute; left: ${F.cap.cx - F.cap.maxW / 2}px; width: ${F.cap.maxW}px; top: ${F.cap.top ?? F.cap.y - F.cap.size * 0.7}px; text-align: center;
        font-family: "Inter"; font-weight: 600; font-size: ${F.cap.size}px; line-height: 1.2; letter-spacing: -0.012em; color: var(--deep); opacity: 0; }
      .cap.light { color: var(--cream); }
    </style>
  </head>
  <body>
    <div id="root" data-composition-id="main" data-start="0" data-duration="${DURATION}" data-width="${W}" data-height="${H}">
      <div class="full" id="glow"></div>
      <div class="full" id="warm"></div>
      <div class="full" id="sun"></div>
      ${hills("day", ["#E3ECE2", "#D2E3D5", "#BFD8C5"])}

      ${cards}
      ${sms}

      <div id="logo"><img id="logo-icon" src="assets/brand/ranga-icon.svg" alt=""><img id="logo-word" src="assets/brand/ranga-wordmark.svg" alt=""></div>

      <div id="phone"><div id="screen"><div id="screens">${screens}</div></div></div>

      <!-- Callouts -->
      <div class="callout" id="co-net" style="top:${co.cy - 250}px"><div class="panel">
        <div class="row"><div class="tile-ic">${ICON.phone()}</div><div class="lbl">Mobile money</div><div class="amt">RWF 225,500</div></div>
        <div class="row"><div class="tile-ic">${ICON.bank()}</div><div class="lbl">Bank and savings</div><div class="amt">RWF 5,410,000</div></div>
        <div class="row"><div class="tile-ic">${ICON.cash()}</div><div class="lbl">Cash</div><div class="amt">RWF 45,000</div></div>
        <div class="row"><div class="tile-ic">${ICON.bank("#8A3B1E")}</div><div class="lbl">Car loan</div><div class="amt neg">−RWF 3,750,000</div></div>
        <div class="rule"></div>
        <div class="kicker">NET WORTH</div>
        <div class="big"><span class="cur">RWF</span><span class="num" id="networth">1,930,500</span></div>
      </div></div>

      <div class="callout" id="co-sms" style="top:${co.cy - 110}px"><div class="sms" style="position:relative;opacity:1;transform:none;padding:26px 30px 28px"><div class="sms-head"><span class="sms-ic">${ICON.msg()}</span>Messages · now</div><div class="sms-text" style="font-size:32px">RWF 12,500 paid to Kigali Fresh Market.</div></div></div>
      <div class="callout" id="co-tx" style="top:${co.cy - 120}px"><div class="panel">
        <div class="tx"><div class="tile-ic">${ICON.food()}</div><div><div class="t1">Food and groceries</div><div class="t2">Kigali Fresh Market</div></div><div class="amt">−RWF 12,500</div></div>
        <div class="tag"><i>${ICON.check()}</i>Recorded from SMS</div>
      </div></div>

      <div class="callout" id="co-scan" style="top:${co.cy - (F.sizes.scan + 80) / 2 - 60}px">
        <div class="scanner"><div class="bracket tl"></div><div class="bracket tr"></div><div class="bracket bl"></div><div class="bracket br"></div>${qrSvg(F.sizes.scan - 40)}<div id="scanline"></div></div>
        <div class="paid" id="paid"><i>${ICON.check()}</i><div><div class="p1">Paid RWF 8,000</div><div class="p2">Corner bakery</div></div></div>
      </div>

      <div class="callout" id="co-due" style="top:${co.cy - 70}px"><div class="overdue"><div class="bang">!</div><div><div class="o1">1 payment overdue</div><div class="o2">Due 14 Nov</div></div><div class="rev">Review ›</div></div></div>

      <div class="callout" id="co-loan" style="top:${co.cy - 150}px"><div class="panel">
        <div class="tx"><div class="tile-ic">${ICON.bank()}</div><div><div class="t1">Car loan</div><div class="t2">14% a year</div></div><div class="amt">25% repaid</div></div>
        <div class="bar"><div id="barfill"></div></div>
        <div class="split"><div>Repaid<b>RWF 1,250,000</b></div><div class="r">Left<b>RWF 3,750,000</b></div></div>
      </div></div>

      <!-- Privacy -->
      <div class="full" id="night">
        ${hills("night", ["#0A4632", "#0C4F38", "#0F5A40"])}
      </div>
      <svg id="lockphone" viewBox="0 0 220 420">
        <rect x="6" y="6" width="208" height="408" rx="38" fill="rgba(250,248,243,0.04)" stroke="#FAF8F3" stroke-opacity="0.85" stroke-width="5"/>
        <g id="lock" transform="translate(110 215)">
          <path id="shackle" d="M-30 -8 V-34 a30 30 0 0 1 60 0 V-8" fill="none" stroke="#94F5A0" stroke-width="10" stroke-linecap="round"/>
          <rect x="-46" y="-12" width="92" height="74" rx="16" fill="#94F5A0"/>
          <circle cx="0" cy="18" r="9" fill="#073D2C"/><rect x="-3.5" y="20" width="7" height="20" rx="3.5" fill="#073D2C"/>
        </g>
      </svg>
      <div class="pills"><div class="pill" id="pill0">Encrypted</div><div class="pill" id="pill1">No account</div><div class="pill" id="pill2">No cloud</div></div>

      <!-- End card -->
      <img id="end-icon" src="assets/brand/ranga-icon.svg" alt="">
      <img id="end-word" src="assets/brand/ranga-wordmark.svg" alt="">
      <div id="end-tag">All your money,${E.tagW ? "<br>" : " "}finally in one place.</div>
      <div id="end-btn"><span>Get it on Google Play</span></div>

      ${captions}

    <audio id="music" data-start="0" data-duration="${DURATION}" data-track-index="1" data-volume="0.15" data-fade-in="0.8" data-fade-out="2.2" src="assets/audio/music.mp3"></audio>
    ${vo}
    <audio id="sfx-logo" data-start="5.22" data-duration="0.19" data-track-index="12" data-volume="0.45" src="assets/audio/impactSoft_medium_001.ogg"></audio>
    <audio id="sfx-rec" data-start="10.15" data-duration="0.19" data-track-index="13" data-volume="0.4" src="assets/audio/drop_002.ogg"></audio>
    <audio id="sfx-paid" data-start="14.75" data-duration="0.11" data-track-index="14" data-volume="0.4" src="assets/audio/drop_001.ogg"></audio>
    <audio id="sfx-end" data-start="27.25" data-duration="1.48" data-track-index="15" data-volume="0.3" src="assets/audio/impactBell_heavy_000.ogg"></audio>
    </div>

    <script>
      const GATHER = ${JSON.stringify(F.cards.map((c) => [(L.cx ?? W / 2) - c.x, L.y - c.y]))};
      const CAPS = ${JSON.stringify(CAPTIONS.map(([a, b]) => [a, b]))};
      const tl = gsap.timeline({ paused: true });
      const ease = "power3.out", soft = "sine.inOut";
      const show = (t, sel, d = 0.6, from = { y: 24 }) => tl.fromTo(sel, { opacity: 0, ...from }, { opacity: 1, x: 0, y: 0, scale: 1, duration: d, ease }, t);
      const hide = (t, sel, d = 0.4, to = {}) => tl.to(sel, { opacity: 0, duration: d, ease: "power2.in", ...to }, t);

      // ---- Land and light: slow parallax for the whole film
      tl.fromTo(".hills.day .h1", { x: 0 }, { x: -24, duration: ${DURATION}, ease: "none" }, 0);
      tl.fromTo(".hills.day .h2", { x: 0 }, { x: -44, duration: ${DURATION}, ease: "none" }, 0);
      tl.fromTo(".hills.day .h3", { x: 0 }, { x: -70, duration: ${DURATION}, ease: "none" }, 0);
      tl.fromTo("#sun", { opacity: 0.7, scale: 1 }, { opacity: 1, scale: 1.06, duration: 5, ease: soft }, 0);
      tl.to(["#warm", "#sun"], { opacity: 0, duration: 1.2, ease: soft }, 4.8);
      tl.fromTo(".hills.day", { opacity: 1 }, { opacity: 0.55, duration: 1.2, ease: soft }, 4.8);

      // ---- 1. Problem: balances scattered, messages piling up (0 – 5)
      [0, 1, 2].forEach((i) => {
        tl.fromTo("#bcard" + i, { opacity: 0, y: 30, scale: 0.94 }, { opacity: 1, y: 0, scale: 1, duration: 0.8, ease }, 0.15 + i * 0.22);
        tl.to("#bcard" + i, { y: -14, duration: 4, ease: soft }, 1.0);
      });
      ${JSON.stringify(F.sms.items.map((_, i) => i))}.forEach((i) => {
        tl.fromTo("#sms" + i, { opacity: 0, y: -26, scale: 0.96 }, { opacity: 1, y: 0, scale: 1, duration: 0.5, ease: "back.out(1.4)" }, 0.75 + i * 0.44);
      });
      tl.to(".sms", { y: "+=10", opacity: 0, duration: 0.55, ease: "power2.in", stagger: 0.04 }, 4.55);
      // Balances gather into the mark
      [0, 1, 2].forEach((i) => {
        tl.to("#bcard" + i, { x: GATHER[i][0], y: GATHER[i][1], rotation: 0, scale: 0.4, opacity: 0, duration: 0.75, ease: "power3.in" }, 4.55 + i * 0.04);
      });

      // ---- 2. Reveal: logo, then Home with net worth (5 – 9)
      // beat-locked: 5.34s
      tl.fromTo("#logo-icon", { opacity: 0, scale: 0.6 }, { opacity: 1, scale: 1, duration: 0.55, ease: "back.out(1.6)" }, 5.0);
      tl.fromTo("#logo-word", { opacity: 0, y: 16 }, { opacity: 1, y: 0, duration: 0.6, ease }, 5.45);
      tl.to("#logo", { y: -50, opacity: 0, duration: 0.5, ease: "power2.in" }, 6.45);
      tl.fromTo("#phone", { opacity: 0, y: 140, scale: 0.94 }, { opacity: 1, y: 0, scale: 1, duration: 0.9, ease }, 6.6);
      tl.set("#scr-home", { opacity: 1 }, 6.6);
      show(7.15, "#co-net", 0.7, { y: 30 });
      const nw = { v: 0 };
      tl.fromTo(nw, { v: 0 }, { v: 1930500, duration: 1.1, ease: "power2.out",
        onUpdate: () => { document.getElementById("networth").textContent = Math.round(nw.v / 500) * 500 === 0 ? "0" : (Math.round(nw.v / 500) * 500).toLocaleString("en-US"); } }, 7.35);
      hide(8.75, "#co-net", 0.35, { y: -16 });

      // Screen change inside the phone
      const swap = (t, from, to) => {
        tl.fromTo("#scr-" + to, { opacity: 0, x: 70 }, { opacity: 1, x: 0, duration: 0.5, ease }, t);
        tl.to("#scr-" + from, { opacity: 0, duration: 0.3, ease: "power1.in" }, t + 0.2);
      };

      // ---- 3. Activity: an SMS becomes a recorded payment (9 – 13)
      swap(9.0, "home", "activity");
      show(9.35, "#co-sms", 0.55, { y: -24 });
      tl.to("#co-sms", { opacity: 0, scale: 0.92, y: 20, duration: 0.3, ease: "power2.in" }, 10.0);
      tl.fromTo("#co-tx", { opacity: 0, scale: 0.92, y: -10 }, { opacity: 1, scale: 1, y: 0, duration: 0.5, ease: "back.out(1.5)" }, 10.15);
      hide(13.05, "#co-tx", 0.3, { y: -16 });

      // ---- 4. Pay: send, or scan a merchant code (13 – 16.2)
      swap(13.0, "activity", "pay");
      show(13.3, "#co-scan", 0.6, { y: 30 });
      tl.set("#paid", { opacity: 0 }, 0);
      tl.fromTo("#scanline", { y: 0 }, { y: ${F.sizes.scan}, duration: 0.7, ease: soft, yoyo: true, repeat: 1 }, 13.7);
      tl.to("#scanline", { opacity: 0, duration: 0.2 }, 15.1);
      tl.fromTo("#paid", { opacity: 0, y: 16, scale: 0.9 }, { opacity: 1, y: 0, scale: 1, duration: 0.45, ease: "back.out(1.6)" }, 14.75);
      hide(15.95, "#co-scan", 0.35, { y: -16 });

      // ---- 5. Planned payments: dots on due days, the overdue banner (16.2 – 19.4)
      swap(16.2, "pay", "planned");
      // beat-grid: rings at 16.93, 17.47, 18.02, 18.56
      [16.93, 17.47, 18.02, 18.56].forEach((t, i) => {
        tl.fromTo("#ring" + i, { opacity: 0, scale: 0.45 }, { opacity: 1, scale: 1, duration: 0.35, ease }, t - 0.1);
        tl.to("#ring" + i, { opacity: 0, scale: 1.25, duration: 0.6, ease: "power1.out" }, t + 0.35);
      });
      // beat-locked: 17.47s
      tl.fromTo("#co-due", { opacity: 0, y: 26, scale: 0.96 }, { opacity: 1, y: 0, scale: 1, duration: 0.6, ease: "back.out(1.4)" }, 16.95);
      tl.to("#co-due", { scale: 1.03, duration: 0.35, ease: soft, yoyo: true, repeat: 1 }, 18.0);
      hide(19.15, "#co-due", 0.35, { y: -16 });

      // ---- 6. Loans: what is left, what is repaid (19.4 – 22.2)
      swap(19.4, "planned", "loans");
      show(19.7, "#co-loan", 0.6, { y: 30 });
      tl.fromTo("#barfill", { scaleX: 0 }, { scaleX: 1, duration: 1.0, ease: "power2.out" }, 20.1);
      hide(21.95, "#co-loan", 0.35, { y: -16 });

      // Gentle phone drift through the feature scenes
      tl.fromTo("#phone", { rotation: 0 }, { rotation: -1.2, duration: 6, ease: soft }, 7.5);
      tl.to("#phone", { rotation: 0.8, duration: 8.5, ease: soft }, 13.5);

      // ---- 7. Privacy: on your phone, encrypted (22.2 – 26.8)
      tl.to("#phone", { opacity: 0, scale: 0.94, duration: 0.5, ease: "power2.in" }, 22.0);
      tl.to("#night", { opacity: 1, duration: 0.6, ease: soft }, 22.1);
      tl.fromTo(".hills.night .h3", { x: 0 }, { x: -40, duration: 5, ease: "none" }, 22.1);
      tl.fromTo("#lockphone", { opacity: 0, y: 30 }, { opacity: 1, y: 0, duration: 0.7, ease }, 22.35);
      // beat-locked: 22.93s — the lock closes
      tl.fromTo("#shackle", { y: -22 }, { y: 0, duration: 0.3, ease: "back.out(2.2)" }, 22.8);
      ["#pill0", "#pill1", "#pill2"].forEach((p, i) => show([23.6, 24.45, 25.15][i], p, 0.5, { y: 18 }));
      tl.to(["#lockphone", ".pill"], { opacity: 0, duration: 0.45, ease: "power2.in" }, 26.4);
      tl.to("#night", { opacity: 0, duration: 0.7, ease: soft }, 26.6);

      // ---- 8. End card (26.8 – 30)
      tl.fromTo("#end-icon", { opacity: 0, scale: 0.7 }, { opacity: 1, scale: 1, duration: 0.6, ease: "back.out(1.5)" }, 26.95);
      show(27.25, "#end-word", 0.6, { y: 14 });
      show(27.6, "#end-tag", 0.6, { y: 18 });
      show(27.85, "#end-btn", 0.5, { y: 18 });

      // ---- Captions
      CAPS.forEach(([a, b], i) => {
        tl.fromTo("#cap" + i, { opacity: 0, y: 10 }, { opacity: 1, y: 0, duration: 0.25, ease }, a);
        tl.to("#cap" + i, { opacity: 0, duration: 0.2, ease: "power1.in" }, b - 0.2);
      });
      tl.set("#cap9", { className: "cap light" }, 0);

      tl.to({}, { duration: 0.01 }, ${DURATION - 0.01});
      window.__timelines = window.__timelines || {};
      window.__timelines["main"] = tl;
      tl.seek(0);
    </script>
  </body>
</html>
`;
}

function copyDir(src, dst) {
  fs.mkdirSync(dst, { recursive: true });
  for (const e of fs.readdirSync(src, { withFileTypes: true })) {
    const s = path.join(src, e.name), d = path.join(dst, e.name);
    if (e.isDirectory()) copyDir(s, d);
    else fs.copyFileSync(s, d);
  }
}

for (const fmt of Object.keys(FORMATS)) {
  const dir = path.join(here, fmt);
  fs.mkdirSync(dir, { recursive: true });
  copyDir(path.join(here, "shared", "assets"), path.join(dir, "assets"));
  fs.writeFileSync(path.join(dir, "index.html"), html(fmt));
  fs.writeFileSync(path.join(dir, "meta.json"), JSON.stringify({ id: `ranga-launch-${fmt}`, name: `Ranga launch (${fmt})` }, null, 2));
  fs.writeFileSync(path.join(dir, "hyperframes.json"), JSON.stringify({ paths: { assets: "assets" }, media: { autoProxy: true } }, null, 2));
  console.log("wrote", fmt);
}
