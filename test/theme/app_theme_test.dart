import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_theme.dart';

double _contrast(Color a, Color b) {
  final high = a.computeLuminance() > b.computeLuminance() ? a : b;
  final low = identical(high, a) ? b : a;
  return (high.computeLuminance() + 0.05) / (low.computeLuminance() + 0.05);
}

/// Grey, allowing the design's slight warmth but no colour from the seed.
bool _isNeutral(Color color) {
  final channels = [color.r, color.g, color.b];
  final spread =
      channels.reduce((a, b) => a > b ? a : b) -
      channels.reduce((a, b) => a < b ? a : b);
  return spread <= 10 / 255;
}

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

  for (final dark in [false, true]) {
    test(
      'saved steel blue loads independently of brightness, dark=$dark',
      () async {
        final store = FakeAppThemeStore()
          ..dark = dark
          ..accent = AppAccent.steelBlue;
        final theme = AppTheme(store: store);
        await theme.load();
        expect(theme.isDark, dark);
        expect(theme.accent, AppAccent.steelBlue);
        expect(
          RangaColors.primary,
          paletteFor(isDark: dark, accent: AppAccent.steelBlue).primary,
        );
        await theme.setDark(!dark);
        expect(theme.accent, AppAccent.steelBlue);
        expect(store.accent, AppAccent.steelBlue);
        expect(theme.isDark, !dark);
      },
    );
  }

  test(
    'accent changes immediately, persists, and notifies listeners',
    () async {
      final store = FakeAppThemeStore();
      final theme = AppTheme(store: store);
      var changes = 0;
      theme.addListener(() => changes++);
      await theme.setAccent(AppAccent.steelBlue);
      expect(changes, 1);
      expect(store.accent, AppAccent.steelBlue);
      final reopened = AppTheme(store: store);
      await reopened.load();
      expect(reopened.accent, AppAccent.steelBlue);
      await reopened.setAccent(AppAccent.green);
      expect(RangaColors.primary, lightPalette.primary);
    },
  );

  test('failed accent read retains dark mode and defaults to green', () async {
    final theme = AppTheme(
      store: FakeAppThemeStore()
        ..dark = true
        ..failsOnAccentRead = true,
    );
    await theme.load();
    expect(theme.isDark, isTrue);
    expect(theme.accent, AppAccent.green);
  });

  test('failed brightness read still loads the saved accent', () async {
    final theme = AppTheme(
      store: FakeAppThemeStore()
        ..failsOnRead = true
        ..accent = AppAccent.steelBlue,
    );
    await theme.load();
    expect(theme.isDark, isFalse);
    expect(theme.accent, AppAccent.steelBlue);
  });

  test('failed accent write applies until restart', () async {
    final store = FakeAppThemeStore()..failsOnWrite = true;
    final theme = AppTheme(store: store);
    await theme.setAccent(AppAccent.steelBlue);
    expect(theme.accent, AppAccent.steelBlue);
    expect(store.accent, AppAccent.green);
  });

  test(
    'secure preferences preserve existing dark mode and default missing accent',
    () async {
      FlutterSecureStorage.setMockInitialValues({'ranga_dark_mode_v1': 'yes'});
      final theme = AppTheme();
      await theme.load();
      expect(theme.isDark, isTrue);
      expect(theme.accent, AppAccent.green);
      await theme.setAccent(AppAccent.steelBlue);
      final reopened = AppTheme();
      await reopened.load();
      expect(reopened.accent, AppAccent.steelBlue);
      expect(reopened.isDark, isTrue);
      FlutterSecureStorage.setMockInitialValues({'ranga_accent_v1': 'unknown'});
      await reopened.load();
      expect(reopened.accent, AppAccent.green);
    },
  );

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
    for (final palette in [
      lightPalette,
      darkPalette,
      steelBlueLightPalette,
      steelBlueDarkPalette,
      brassLightPalette,
      brassDarkPalette,
    ]) {
      for (final (background, foreground) in [
        (palette.background, palette.text),
        (palette.background, palette.secondaryText),
        (palette.background, palette.primary),
        (palette.background, palette.positive),
        (palette.background, palette.error),
        (palette.iconTint, palette.primary),
        (palette.warningSurface, palette.warningText),
        (palette.primaryFill, palette.onPrimaryFill),
        (palette.background, palette.tertiaryText),
        (palette.card, palette.secondaryText),
        (palette.raised, palette.softText),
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

  test(
    'steel blue updates decoration and navigation, with readable selection',
    () {
      RangaColors.use(steelBlueDarkPalette);
      expect(
        RangaColors.heroShapeLight.b,
        greaterThan(RangaColors.heroShapeLight.g),
      );
      expect(
        RangaColors.heroShapeDark.b,
        greaterThan(RangaColors.heroShapeDark.g),
      );
      expect(
        _contrast(RangaColors.mainActionSelected, RangaColors.mainActionInk),
        greaterThanOrEqualTo(4.5),
      );
      expect(RangaColors.positive, darkPalette.positive);
      expect(RangaColors.error, darkPalette.error);
      final scheme = buildRangaTheme().colorScheme;
      expect(_isNeutral(scheme.surface), isTrue);
      expect(_isNeutral(scheme.surfaceContainerHighest), isTrue);
    },
  );
}
