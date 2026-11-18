import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// A well-known subscription, shown as its initial on its brand colour. No
/// logos: every one looks the same way, and none is anyone's artwork.
class SubscriptionMark {
  const SubscriptionMark(this.name, this.initial, this.color, this.aliases);

  final String name;
  final String initial;
  final Color color;

  /// What a plan's name can say for it, such as `amazon prime`, written as
  /// [subscriptionMarkFor] reads a name.
  final List<String> aliases;
}

/// The subscriptions Ranga knows, by name. Brand colours are approximate.
const List<SubscriptionMark> subscriptionMarks = [
  SubscriptionMark('Netflix', 'N', Color(0xFFE50914), ['netflix']),
  SubscriptionMark('Prime Video', 'P', Color(0xFF00A8E1), [
    'prime video',
    'amazon prime',
    'prime',
  ]),
  SubscriptionMark('Disney+', 'D+', Color(0xFF113CCF), [
    'disney plus',
    'disney',
  ]),
  SubscriptionMark('YouTube Music', 'Y', Color(0xFFFF0000), ['youtube music']),
  SubscriptionMark('YouTube Premium', 'Y', Color(0xFFFF0000), [
    'youtube premium',
    'youtube',
  ]),
  SubscriptionMark('Spotify', 'S', Color(0xFF1DB954), ['spotify']),
  SubscriptionMark('Apple Music', 'A', Color(0xFFFA243C), ['apple music']),
  SubscriptionMark('Apple TV+', 'tv', Color(0xFF000000), ['apple tv']),
  SubscriptionMark('Apple One', 'A', Color(0xFF000000), ['apple one']),
  SubscriptionMark('iCloud', 'i', Color(0xFF3693F3), ['icloud']),
  SubscriptionMark('Google One', 'G', Color(0xFF4285F4), [
    'google one',
    'google storage',
  ]),
  SubscriptionMark('Gemini', 'G', Color(0xFF1A73E8), ['gemini', 'google ai']),
  SubscriptionMark('Claude', 'C', Color(0xFFD97757), ['claude', 'anthropic']),
  SubscriptionMark('ChatGPT', 'C', Color(0xFF10A37F), [
    'chatgpt',
    'chat gpt',
    'openai',
  ]),
  SubscriptionMark('Perplexity', 'P', Color(0xFF20808D), ['perplexity']),
  SubscriptionMark('Microsoft 365', 'M', Color(0xFFD83B01), [
    'microsoft 365',
    'office 365',
    'microsoft',
  ]),
  SubscriptionMark('Canva', 'C', Color(0xFF00C4CC), ['canva']),
  SubscriptionMark('Adobe', 'A', Color(0xFFFA0F00), [
    'adobe',
    'creative cloud',
    'photoshop',
  ]),
  SubscriptionMark('Showmax', 'S', Color(0xFFE5004B), ['showmax']),
  SubscriptionMark('DStv', 'D', Color(0xFF0096D6), ['dstv']),
  SubscriptionMark('Canal+', 'C+', Color(0xFF000000), ['canal plus', 'canal']),
  SubscriptionMark('Starlink', 'S', Color(0xFF000000), ['starlink']),
  SubscriptionMark('HBO Max', 'H', Color(0xFF5822B4), ['hbo max', 'hbo']),
  SubscriptionMark('Deezer', 'D', Color(0xFFA238FF), ['deezer']),
  SubscriptionMark('Audiomack', 'A', Color(0xFFFFA200), ['audiomack']),
  SubscriptionMark('Audible', 'A', Color(0xFFF8991C), ['audible']),
  SubscriptionMark('Dropbox', 'D', Color(0xFF0061FF), ['dropbox']),
  SubscriptionMark('Notion', 'N', Color(0xFF000000), ['notion']),
  SubscriptionMark('GitHub', 'G', Color(0xFF181717), ['github', 'copilot']),
  SubscriptionMark('Figma', 'F', Color(0xFFF24E1E), ['figma']),
  SubscriptionMark('Duolingo', 'D', Color(0xFF58CC02), ['duolingo']),
  SubscriptionMark('LinkedIn', 'in', Color(0xFF0A66C2), ['linkedin']),
  SubscriptionMark('Zoom', 'Z', Color(0xFF0B5CFF), ['zoom']),
  SubscriptionMark('Xbox', 'X', Color(0xFF107C10), ['xbox', 'game pass']),
  SubscriptionMark('PlayStation Plus', 'P', Color(0xFF003791), [
    'playstation',
    'ps plus',
  ]),
];

/// A name in lower case, with `+` as ` plus ` and anything else that isn't a
/// letter or digit as a space: `Disney+ (family)` is `disney plus family`.
String _plain(String text) => text
    .toLowerCase()
    .replaceAll('+', ' plus ')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

/// Every alias, longest first, so `youtube music` wins over `youtube`.
final List<(String, SubscriptionMark)> _byAlias = [
  for (final mark in subscriptionMarks)
    for (final alias in mark.aliases) (alias, mark),
]..sort((x, y) => y.$1.length.compareTo(x.$1.length));

/// The known subscription a plan's [title] names, if any: whole words, in
/// any case, with anything else around them, so `Netflix premium` and
/// `My Netflix` are both Netflix.
SubscriptionMark? subscriptionMarkFor(String title) {
  final words = ' ${_plain(title)} ';
  for (final (alias, mark) in _byAlias) {
    if (words.contains(' $alias ')) return mark;
  }
  return null;
}

/// A subscription's initial on its colour, the size of an icon tile.
class SubscriptionTile extends StatelessWidget {
  const SubscriptionTile(this.mark, {super.key, this.size = 40});

  final SubscriptionMark mark;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Dark text on light colours, white on the rest, so it reads on both.
    final ink = mark.color.computeLuminance() > 0.4
        ? const Color(0xFF111111)
        : Colors.white;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: mark.color,
          borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
          border: Border.all(color: RangaColors.border),
        ),
        child: Text(
          mark.initial,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: RangaText.body.copyWith(
            color: ink,
            fontSize: size * 0.42,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      ),
    );
  }
}
