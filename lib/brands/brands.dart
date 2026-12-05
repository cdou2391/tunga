import 'package:flutter/material.dart';

/// What a planned payment is: a bill, which may come once or repeat and may
/// vary, or a subscription, which repeats for as long as the service lasts.
/// Planned income and loan installments are neither.
enum PlannedType {
  bill('BILL'),
  subscription('SUBSCRIPTION');

  const PlannedType(this.wire);

  final String wire;

  static PlannedType? fromWire(String? wire) =>
      values.where((type) => type.wire == wire).firstOrNull;
}

/// A brand's logo file, shipped with the app, and how it fills a circle.
class BrandLogo {
  const BrandLogo(this.asset, {this.zoom = 1, this.inset = 0})
    : isGlyph = false;

  /// A one-colour SVG shape, drawn in white or dark ink on the brand's colour,
  /// as Simple Icons' icons are.
  const BrandLogo.glyph(this.asset) : zoom = 1, inset = 0, isGlyph = true;

  /// Whether it's a one-colour shape rather than a full-colour logo.
  final bool isGlyph;

  /// An SVG, PNG or JPEG under `assets/`.
  final String asset;

  /// How much larger it's drawn than the circle, to crop away what's around
  /// its own shape, such as the white around MTN's circle.
  final double zoom;

  /// The space kept around a logo with no background of its own, as a share
  /// of the circle. It then sits on white.
  final double inset;
}

/// A company, institution, merchant or service tunga recognises. Only what
/// tunga already knew is here: see `docs/TUNGA-BRANDS.md` for where each came
/// from and the state of its logo's clearance.
class Brand {
  const Brand({
    required this.id,
    required this.name,
    this.aliases = const [],
    this.logo,
    this.initial,
    this.color,
    this.categoryId,
    this.types = const {},
    this.assetSource,
  });

  /// Stable, stored on plans: never change one once released.
  final String id;
  final String name;

  /// Other names it goes by, written as [plainName] writes a name, such as
  /// `amazon prime`. The name itself always counts too.
  final List<String> aliases;

  /// A logo file, only once its use is cleared.
  final BrandLogo? logo;

  /// Shown on [color] when there's no logo. Without a colour, the caller's
  /// own icon is shown instead.
  final String? initial;
  final Color? color;

  /// The category a plan for it starts in.
  final String? categoryId;

  /// Which planned payments it's offered for; none for a bank or wallet.
  final Set<PlannedType> types;

  /// Where its logo came from, its licence, and whether its use is cleared.
  final String? assetSource;

  /// Whether it has a look of its own, a logo or a colour, rather than the
  /// caller's icon.
  bool get hasMark => logo != null || color != null;

  /// Its name and aliases, plain.
  Set<String> get names => {plainName(name), ...aliases};
}

const Set<PlannedType> _bill = {PlannedType.bill};
const Set<PlannedType> _subscription = {PlannedType.subscription};
const Set<PlannedType> _both = {PlannedType.bill, PlannedType.subscription};

const String _awaitingClearance =
    'Shipped with the app since commit fac7bd3; trademark clearance pending '
    '(PRD DEC-031).';

/// Every brand tunga recognises.
const List<Brand> brands = [
  // Mobile money and banks, as accounts are set up with them.
  Brand(
    id: 'brand:mtn_momo',
    name: 'MTN MoMo',
    aliases: ['momo', 'mtn mobile money'],
    logo: BrandLogo('assets/logos/mtn_momo.png', zoom: 1.12),
    assetSource: _awaitingClearance,
  ),
  Brand(
    id: 'brand:airtel_money',
    name: 'Airtel Money',
    logo: BrandLogo('assets/logos/airtel_money.png'),
    assetSource: _awaitingClearance,
  ),
  Brand(
    id: 'brand:bank_of_kigali',
    name: 'Bank of Kigali',
    aliases: ['bk'],
    logo: BrandLogo('assets/logos/bank_of_kigali.png'),
    assetSource: _awaitingClearance,
  ),
  Brand(
    id: 'brand:bpr_bank',
    name: 'BPR Bank',
    aliases: ['bpr'],
    logo: BrandLogo('assets/logos/bpr_bank.jpg', zoom: 1.04),
    assetSource: _awaitingClearance,
  ),
  Brand(
    id: 'brand:im_bank',
    name: 'I&M Bank',
    logo: BrandLogo('assets/logos/im_bank.jpg', inset: 0.1),
    assetSource: _awaitingClearance,
  ),
  Brand(id: 'brand:equity_bank', name: 'Equity Bank'),
  Brand(id: 'brand:ecobank', name: 'Ecobank'),
  Brand(id: 'brand:access_bank', name: 'Access Bank'),
  Brand(id: 'brand:gt_bank', name: 'GT Bank', aliases: ['gtbank']),
  Brand(id: 'brand:ncba_bank', name: 'NCBA Bank'),
  Brand(id: 'brand:bank_of_africa', name: 'Bank of Africa'),
  Brand(id: 'brand:zigama_css', name: 'Zigama CSS', aliases: ['zigama']),
  // Utilities, as MTN's texts about bill payments name them.
  Brand(
    id: 'brand:wasac',
    name: 'WASAC',
    categoryId: 'category:water',
    types: _bill,
  ),
  Brand(
    id: 'brand:reg',
    name: 'REG',
    aliases: ['eucl', 'cash power', 'cashpower'],
    categoryId: 'category:electricity',
    types: _bill,
  ),
  // Subscriptions, as plans already recognised them. Colours are approximate.
  Brand(
    id: 'brand:netflix',
    name: 'Netflix',
    aliases: ['netflix'],
    initial: 'N',
    color: Color(0xFFE50914),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/netflix.svg'),
    assetSource: 'Simple Icons 16.39.0, `netflix`, CC0 (icon "Netflix"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:prime_video',
    name: 'Prime Video',
    aliases: ['prime video', 'amazon prime', 'prime'],
    initial: 'P',
    color: Color(0xFF00A8E1),
    categoryId: 'category:subscriptions',
    types: _subscription,
  ),
  Brand(
    id: 'brand:disney_plus',
    name: 'Disney+',
    aliases: ['disney plus', 'disney'],
    initial: 'D+',
    color: Color(0xFF113CCF),
    categoryId: 'category:subscriptions',
    types: _subscription,
  ),
  Brand(
    id: 'brand:youtube_music',
    name: 'YouTube Music',
    aliases: ['youtube music'],
    initial: 'Y',
    color: Color(0xFFFF0000),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/youtubemusic.svg'),
    assetSource: 'Simple Icons 16.39.0, `youtubemusic`, CC0 (icon "YouTube Music"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:youtube_premium',
    name: 'YouTube Premium',
    aliases: ['youtube premium', 'youtube'],
    initial: 'Y',
    color: Color(0xFFFF0000),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/youtube.svg'),
    assetSource: 'Simple Icons 16.39.0, `youtube`, CC0 (icon "YouTube"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:spotify',
    name: 'Spotify',
    aliases: ['spotify'],
    initial: 'S',
    color: Color(0xFF1ED760),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/spotify.svg'),
    assetSource: 'Simple Icons 16.39.0, `spotify`, CC0 (icon "Spotify"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:apple_music',
    name: 'Apple Music',
    aliases: ['apple music'],
    initial: 'A',
    color: Color(0xFFFA243C),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/applemusic.svg'),
    assetSource: 'Simple Icons 16.39.0, `applemusic`, CC0 (icon "Apple Music"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:apple_tv_plus',
    name: 'Apple TV+',
    aliases: ['apple tv'],
    initial: 'tv',
    color: Color(0xFF000000),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/appletv.svg'),
    assetSource: 'Simple Icons 16.39.0, `appletv`, CC0 (icon "Apple TV"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:apple_one',
    name: 'Apple One',
    aliases: ['apple one'],
    initial: 'A',
    color: Color(0xFF000000),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:icloud',
    name: 'iCloud',
    aliases: ['icloud'],
    initial: 'i',
    color: Color(0xFF3693F3),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/icloud.svg'),
    assetSource: 'Simple Icons 16.39.0, `icloud`, CC0 (icon "iCloud"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:google_one',
    name: 'Google One',
    aliases: ['google one', 'google storage'],
    initial: 'G',
    color: Color(0xFF4285F4),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:gemini',
    name: 'Gemini',
    aliases: ['gemini', 'google ai'],
    initial: 'G',
    color: Color(0xFF8E75B2),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/googlegemini.svg'),
    assetSource: 'Simple Icons 16.39.0, `googlegemini`, CC0 (icon "Google Gemini"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:claude',
    name: 'Claude',
    aliases: ['claude', 'anthropic'],
    initial: 'C',
    color: Color(0xFFD97757),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/claude.svg'),
    assetSource: 'Simple Icons 16.39.0, `claude`, CC0 (icon "Claude"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:chatgpt',
    name: 'ChatGPT',
    aliases: ['chatgpt', 'chat gpt', 'openai'],
    initial: 'C',
    color: Color(0xFF10A37F),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:perplexity',
    name: 'Perplexity',
    aliases: ['perplexity'],
    initial: 'P',
    color: Color(0xFF1FB8CD),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/perplexity.svg'),
    assetSource: 'Simple Icons 16.39.0, `perplexity`, CC0 (icon "Perplexity"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:microsoft_365',
    name: 'Microsoft 365',
    aliases: ['microsoft 365', 'office 365', 'microsoft'],
    initial: 'M',
    color: Color(0xFFD83B01),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:canva',
    name: 'Canva',
    aliases: ['canva'],
    initial: 'C',
    color: Color(0xFF00C4CC),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:adobe',
    name: 'Adobe',
    aliases: ['adobe', 'creative cloud', 'photoshop'],
    initial: 'A',
    color: Color(0xFFFA0F00),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:showmax',
    name: 'Showmax',
    aliases: ['showmax'],
    initial: 'S',
    color: Color(0xFFE5004B),
    categoryId: 'category:subscriptions',
    types: _subscription,
  ),
  Brand(
    id: 'brand:dstv',
    name: 'DStv',
    aliases: ['dstv'],
    initial: 'D',
    color: Color(0xFF0096D6),
    categoryId: 'category:subscriptions',
    types: _both,
  ),
  Brand(
    id: 'brand:canal_plus',
    name: 'Canal+',
    aliases: ['canal plus', 'canal'],
    initial: 'C+',
    color: Color(0xFF000000),
    categoryId: 'category:subscriptions',
    types: _both,
  ),
  Brand(
    id: 'brand:starlink',
    name: 'Starlink',
    aliases: ['starlink'],
    initial: 'S',
    color: Color(0xFF000000),
    categoryId: 'category:airtime',
    types: _both,
  ),
  Brand(
    id: 'brand:hbo_max',
    name: 'HBO Max',
    aliases: ['hbo max', 'hbo'],
    initial: 'H',
    color: Color(0xFF000000),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/hbomax.svg'),
    assetSource: 'Simple Icons 16.39.0, `hbomax`, CC0 (icon "HBO Max"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:deezer',
    name: 'Deezer',
    aliases: ['deezer'],
    initial: 'D',
    color: Color(0xFFA238FF),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/deezer.svg'),
    assetSource: 'Simple Icons 16.39.0, `deezer`, CC0 (icon "Deezer"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:audiomack',
    name: 'Audiomack',
    aliases: ['audiomack'],
    initial: 'A',
    color: Color(0xFFFFA200),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/audiomack.svg'),
    assetSource: 'Simple Icons 16.39.0, `audiomack`, CC0 (icon "Audiomack"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:audible',
    name: 'Audible',
    aliases: ['audible'],
    initial: 'A',
    color: Color(0xFFF8991C),
    categoryId: 'category:subscriptions',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/audible.svg'),
    assetSource: 'Simple Icons 16.39.0, `audible`, CC0 (icon "Audible"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:dropbox',
    name: 'Dropbox',
    aliases: ['dropbox'],
    initial: 'D',
    color: Color(0xFF0061FF),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/dropbox.svg'),
    assetSource: 'Simple Icons 16.39.0, `dropbox`, CC0 (icon "Dropbox"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:notion',
    name: 'Notion',
    aliases: ['notion'],
    initial: 'N',
    color: Color(0xFF000000),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/notion.svg'),
    assetSource: 'Simple Icons 16.39.0, `notion`, CC0 (icon "Notion"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:github',
    name: 'GitHub',
    aliases: ['github', 'copilot'],
    initial: 'G',
    color: Color(0xFF181717),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/github.svg'),
    assetSource: 'Simple Icons 16.39.0, `github`, CC0 (icon "GitHub"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:figma',
    name: 'Figma',
    aliases: ['figma'],
    initial: 'F',
    color: Color(0xFFF24E1E),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/figma.svg'),
    assetSource: 'Simple Icons 16.39.0, `figma`, CC0 (icon "Figma"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:duolingo',
    name: 'Duolingo',
    aliases: ['duolingo'],
    initial: 'D',
    color: Color(0xFF58CC02),
    categoryId: 'category:education',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/duolingo.svg'),
    assetSource: 'Simple Icons 16.39.0, `duolingo`, CC0 (icon "Duolingo"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:linkedin',
    name: 'LinkedIn',
    aliases: ['linkedin'],
    initial: 'in',
    color: Color(0xFF0A66C2),
    categoryId: 'category:software',
    types: _subscription,
  ),
  Brand(
    id: 'brand:zoom',
    name: 'Zoom',
    aliases: ['zoom'],
    initial: 'Z',
    color: Color(0xFF0B5CFF),
    categoryId: 'category:software',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/zoom.svg'),
    assetSource: 'Simple Icons 16.39.0, `zoom`, CC0 (icon "Zoom"). Trademark not cleared.',
  ),
  Brand(
    id: 'brand:xbox',
    name: 'Xbox',
    aliases: ['xbox', 'game pass'],
    initial: 'X',
    color: Color(0xFF107C10),
    categoryId: 'category:entertainment',
    types: _subscription,
  ),
  Brand(
    id: 'brand:playstation_plus',
    name: 'PlayStation Plus',
    aliases: ['playstation', 'ps plus'],
    initial: 'P',
    color: Color(0xFF0070D1),
    categoryId: 'category:entertainment',
    types: _subscription,
    logo: BrandLogo.glyph('assets/logos/simple_icons/playstation.svg'),
    assetSource: 'Simple Icons 16.39.0, `playstation`, CC0 (icon "PlayStation"). Trademark not cleared.',
  ),
];

/// A name in lower case, with `+` as ` plus ` and anything else that isn't a
/// letter or digit as a space: `Disney+ (family)` is `disney plus family`.
String plainName(String text) => text
    .toLowerCase()
    .replaceAll('+', ' plus ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();
