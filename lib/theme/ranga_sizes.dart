import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// How roomy the window is, in logical pixels. Never the screen's resolution:
/// Flutter's logical pixels already account for pixel density.
enum RangaSizeProfile { compact, standard, spacious }

/// Ranga's sizes for one kind of window: the space around and between things,
/// and how big the main controls are. The theme carries one, picked from the
/// window's size, so a widget reads it with [RangaSizes.of] and never works a
/// size out itself.
///
/// None of these shrink text: text sizes live in the theme, and Android's own
/// text size setting scales them on top.
@immutable
class RangaSizes extends ThemeExtension<RangaSizes> {
  const RangaSizes({
    required this.profile,
    required this.screen,
    required this.screenVertical,
    required this.section,
    required this.card,
    required this.gap,
    required this.tile,
    required this.iconGap,
    required this.iconBox,
    required this.avatar,
    required this.button,
    required this.control,
    required this.keypadKey,
    required this.amount,
    required this.pageTitle,
    required this.sectionTitle,
    required this.nav,
    required this.accountCard,
  });

  /// Below 360 wide, or below 640 tall.
  static const compact = RangaSizes(
    profile: RangaSizeProfile.compact,
    screen: 16,
    screenVertical: 8,
    section: 16,
    card: 12,
    gap: 8,
    tile: 12,
    iconGap: 12,
    iconBox: 40,
    avatar: 20,
    button: 52,
    control: 48,
    keypadKey: 52,
    amount: 36,
    pageTitle: 24,
    sectionTitle: 18,
    nav: 60,
    accountCard: 72,
  );

  /// Most phones.
  static const standard = RangaSizes(
    profile: RangaSizeProfile.standard,
    screen: 16,
    screenVertical: 12,
    section: 20,
    card: 16,
    gap: 12,
    tile: 12,
    iconGap: 12,
    iconBox: 44,
    avatar: 22,
    button: 56,
    control: 48,
    keypadKey: 56,
    amount: 40,
    pageTitle: 26,
    sectionTitle: 20,
    nav: 64,
    accountCard: 80,
  );

  /// At least 412 wide and 800 tall.
  static const spacious = RangaSizes(
    profile: RangaSizeProfile.spacious,
    screen: 20,
    screenVertical: 12,
    section: 24,
    card: 16,
    gap: 12,
    tile: 14,
    iconGap: 14,
    iconBox: 44,
    avatar: 24,
    button: 60,
    control: 52,
    keypadKey: 64,
    amount: 44,
    pageTitle: 28,
    sectionTitle: 20,
    nav: 68,
    accountCard: 84,
  );

  /// The sizes for a window of [size] logical pixels.
  static RangaSizes forWindow(Size size) {
    if (size.width < 360 || size.height < 640) return compact;
    if (size.width >= 412 && size.height >= 800) return spacious;
    return standard;
  }

  /// The sizes of the theme around [context], or [standard] outside one.
  static RangaSizes of(BuildContext context) =>
      Theme.of(context).extension<RangaSizes>() ?? standard;

  final RangaSizeProfile profile;

  /// Space between a screen's content and its left and right edges.
  final double screen;

  /// Space above and below a screen's content.
  final double screenVertical;

  /// Space between the sections of a screen.
  final double section;

  /// Space inside a card.
  final double card;

  /// Space between the fields of a form, and the rows of a list.
  final double gap;

  /// Space inside a row of a list.
  final double tile;

  /// Space between an icon and the text beside it.
  final double iconGap;

  /// The square an icon or logo sits in, at the start of a row.
  final double iconBox;

  /// The radius of a person's round initials.
  final double avatar;

  /// The height of a main button.
  final double button;

  /// The height of a smaller control: a choice, a pill, a menu row. Never
  /// below 48, so each is easy to tap.
  final double control;

  /// The tallest a key of the number pad gets. Short windows get shorter
  /// keys, down to [minTouchTarget].
  final double keypadKey;

  /// The size of the amount being typed on Pay.
  final double amount;

  /// The size of a screen's own title.
  final double pageTitle;

  /// The size of a section's heading.
  final double sectionTitle;

  /// The height of the bottom bar.
  final double nav;

  /// The height of an account's card on Home, at the normal text size.
  final double accountCard;

  /// The smallest a tappable thing can be, from Material's guidance.
  static const double minTouchTarget = 48;

  /// How tall each key of the number pad is in a window [height] tall, less
  /// the system bars: shorter in short windows, but always easy to tap.
  double keypadKeyFor(double height) =>
      (height * 0.068).clamp(minTouchTarget, keypadKey).roundToDouble();

  @override
  RangaSizes copyWith() => this;

  @override
  RangaSizes lerp(RangaSizes? other, double t) {
    if (other == null) return this;
    double mix(double a, double b) => lerpDouble(a, b, t)!;
    return RangaSizes(
      profile: t < 0.5 ? profile : other.profile,
      screen: mix(screen, other.screen),
      screenVertical: mix(screenVertical, other.screenVertical),
      section: mix(section, other.section),
      card: mix(card, other.card),
      gap: mix(gap, other.gap),
      tile: mix(tile, other.tile),
      iconGap: mix(iconGap, other.iconGap),
      iconBox: mix(iconBox, other.iconBox),
      avatar: mix(avatar, other.avatar),
      button: mix(button, other.button),
      control: mix(control, other.control),
      keypadKey: mix(keypadKey, other.keypadKey),
      amount: mix(amount, other.amount),
      pageTitle: mix(pageTitle, other.pageTitle),
      sectionTitle: mix(sectionTitle, other.sectionTitle),
      nav: mix(nav, other.nav),
      accountCard: mix(accountCard, other.accountCard),
    );
  }
}

/// Shorthand for [RangaSizes.of].
extension RangaSizesContext on BuildContext {
  RangaSizes get sizes => RangaSizes.of(this);
}
