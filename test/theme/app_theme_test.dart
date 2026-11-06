import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_theme.dart';

double _contrast(Color a, Color b) {
  final high = a.computeLuminance() > b.computeLuminance() ? a : b;
  final low = identical(high, a) ? b : a;
  return (high.computeLuminance() + 0.05) / (low.computeLuminance() + 0.05);
}

bool _isNeutral(Color color) => color.r == color.g && color.g == color.b;

void main() {
  tearDown(() => RangaColors.use(lightPalette));

  test('it starts light', () async {
    final theme = AppTheme(store: FakeAppThemeStore());
    await theme.load();

    expect(theme.isDark, isFalse);
    expect(RangaColors.background, lightPalette.background);
  });

  test('the saved choice applies when it loads', () async {
    final theme = AppTheme(store: FakeAppThemeStore()..dark = true);
    await theme.load();

    expect(theme.isDark, isTrue);
    expect(RangaColors.background, darkPalette.background);
  });

  test('a storage problem leaves it light', () async {
    final theme = AppTheme(store: FakeAppThemeStore()..failsOnRead = true);
    await theme.load();

    expect(theme.isDark, isFalse);
  });

  test('switching saves it and tells listeners', () async {
    final store = FakeAppThemeStore();
    final theme = AppTheme(store: store);
    var told = 0;
    theme.addListener(() => told++);

    await theme.setDark(true);

    expect(theme.isDark, isTrue);
    expect(store.dark, isTrue);
    expect(told, 1);
  });

  test('a failed save still switches', () async {
    final theme = AppTheme(store: FakeAppThemeStore()..failsOnWrite = true);

    await theme.setDark(true);

    expect(theme.isDark, isTrue);
  });

  test('dark mode\'s black has no tint', () {
    expect(_isNeutral(darkPalette.background), isTrue);
    expect(_isNeutral(darkPalette.iconTint), isTrue);
    expect(_isNeutral(darkPalette.border), isTrue);
    expect(_isNeutral(darkPalette.text), isTrue);
    expect(_isNeutral(darkPalette.secondaryText), isTrue);
  });

  test('dark theme\'s surfaces have no green from the seed color', () {
    RangaColors.use(darkPalette);
    final scheme = buildRangaTheme().colorScheme;

    expect(scheme.brightness, Brightness.dark);
    for (final color in [
      scheme.surface,
      scheme.surfaceDim,
      scheme.surfaceBright,
      scheme.surfaceContainerLowest,
      scheme.surfaceContainerLow,
      scheme.surfaceContainer,
      scheme.surfaceContainerHigh,
      scheme.surfaceContainerHighest,
      scheme.secondaryContainer,
    ]) {
      expect(_isNeutral(color), isTrue, reason: '$color');
    }
  });

  test('text and icons are readable in both palettes', () {
    for (final palette in [lightPalette, darkPalette]) {
      for (final (background, foreground) in [
        (palette.background, palette.text),
        (palette.background, palette.secondaryText),
        (palette.background, palette.primary),
        (palette.background, palette.positive),
        (palette.background, palette.error),
        (palette.iconTint, palette.primary),
        (palette.warningSurface, palette.warningText),
        (palette.primaryFill, Colors.white),
        (palette.darkEvergreen, Colors.white),
        (palette.primary, palette.onPrimary),
      ]) {
        expect(
          _contrast(background, foreground),
          greaterThanOrEqualTo(4.5),
          reason: 'dark ${palette.isDark}: $foreground on $background',
        );
      }
    }
  });

  test('dark mode is flat and uses one background too', () {
    RangaColors.use(darkPalette);
    final theme = buildRangaTheme();

    expect(RangaColors.surface, RangaColors.background);
    expect(theme.scaffoldBackgroundColor, RangaColors.background);
    expect(theme.cardTheme.elevation, 0);
    expect(theme.dialogTheme.elevation, 0);
    expect(theme.bottomSheetTheme.modalElevation, 0);
  });
}
