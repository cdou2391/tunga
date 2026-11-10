import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum AppAccent {
  green('Green'),
  steelBlue('Steel blue');

  const AppAccent(this.label);
  final String label;
}

/// One complete set of the app's colors.
class RangaPalette {
  const RangaPalette({
    required this.isDark,
    required this.primary,
    required this.primaryFill,
    required this.onPrimary,
    required this.darkEvergreen,
    required this.stackMiddle,
    required this.stackBack,
    required this.iconTint,
    required this.peekBlue,
    required this.peekLilac,
    required this.background,
    required this.text,
    required this.secondaryText,
    required this.positive,
    required this.border,
    required this.error,
    required this.warningSurface,
    required this.warningText,
    this.accent = AppAccent.green,
  });

  final bool isDark;
  final AppAccent accent;

  /// For icons, links, and anything else drawn on the background.
  final Color primary;

  /// For large areas of the accent color, with white on top.
  final Color primaryFill;
  final Color onPrimary;
  final Color darkEvergreen;
  final Color stackMiddle;
  final Color stackBack;
  final Color iconTint;
  final Color peekBlue;
  final Color peekLilac;
  final Color background;
  final Color text;
  final Color secondaryText;
  final Color positive;
  final Color border;
  final Color error;
  final Color warningSurface;
  final Color warningText;
}

const RangaPalette lightPalette = RangaPalette(
  isDark: false,
  primary: Color(0xFF006747),
  primaryFill: Color(0xFF006747),
  onPrimary: Colors.white,
  darkEvergreen: Color(0xFF073D2C),
  stackMiddle: Color(0xFF6FA88F),
  stackBack: Color(0xFFB9D6C7),
  iconTint: Color(0xFFE6F2EC),
  peekBlue: Color(0xFFE8F0FB),
  peekLilac: Color(0xFFF1E9F6),
  background: Color(0xFFFAF9F6),
  text: Color(0xFF14241D),
  secondaryText: Color(0xFF66736B),
  positive: Color(0xFF137B51),
  border: Color(0xFFEFEDE8),
  error: Color(0xFFA3312A),
  warningSurface: Color(0xFFFBF1DC),
  warningText: Color(0xFF6B4A0B),
);

/// A neutral black, with no tint, and green only where light mode has it.
const RangaPalette darkPalette = RangaPalette(
  isDark: true,
  primary: Color(0xFF6FD0A3),
  primaryFill: Color(0xFF006747),
  onPrimary: Color(0xFF06291C),
  darkEvergreen: Color(0xFF0B4F3A),
  stackMiddle: Color(0xFF2F5A48),
  stackBack: Color(0xFF1E3A2E),
  iconTint: Color(0xFF232323),
  peekBlue: Color(0xFF232323),
  peekLilac: Color(0xFF1C1C1C),
  background: Color(0xFF121212),
  text: Color(0xFFEDEDED),
  secondaryText: Color(0xFFA3A3A3),
  positive: Color(0xFF6FD0A3),
  border: Color(0xFF2A2A2A),
  error: Color(0xFFF08A83),
  warningSurface: Color(0xFF3A2E12),
  warningText: Color(0xFFF0D08A),
);

const RangaPalette steelBlueLightPalette = RangaPalette(
  isDark: false,
  accent: AppAccent.steelBlue,
  primary: Color(0xFF356E9B),
  primaryFill: Color(0xFF32658E),
  onPrimary: Colors.white,
  darkEvergreen: Color(0xFF173D59),
  stackMiddle: Color(0xFF8EADC4),
  stackBack: Color(0xFFCCDBE6),
  iconTint: Color(0xFFE5EFF6),
  peekBlue: Color(0xFFE8F0FB),
  peekLilac: Color(0xFFF1E9F6),
  background: Color(0xFFFAF9F6),
  text: Color(0xFF14241D),
  secondaryText: Color(0xFF66736B),
  positive: Color(0xFF137B51),
  border: Color(0xFFEFEDE8),
  error: Color(0xFFA3312A),
  warningSurface: Color(0xFFFBF1DC),
  warningText: Color(0xFF6B4A0B),
);

const RangaPalette steelBlueDarkPalette = RangaPalette(
  isDark: true,
  accent: AppAccent.steelBlue,
  primary: Color(0xFF8DB9DD),
  primaryFill: Color(0xFF32658E),
  onPrimary: Color(0xFF0B263B),
  darkEvergreen: Color(0xFF193F5E),
  stackMiddle: Color(0xFF36536A),
  stackBack: Color(0xFF243D50),
  iconTint: Color(0xFF232323),
  peekBlue: Color(0xFF232323),
  peekLilac: Color(0xFF1C1C1C),
  background: Color(0xFF121212),
  text: Color(0xFFEDEDED),
  secondaryText: Color(0xFFA3A3A3),
  positive: Color(0xFF6FD0A3),
  border: Color(0xFF2A2A2A),
  error: Color(0xFFF08A83),
  warningSurface: Color(0xFF3A2E12),
  warningText: Color(0xFFF0D08A),
);

RangaPalette paletteFor({required bool isDark, required AppAccent accent}) =>
    switch (accent) {
      AppAccent.green => isDark ? darkPalette : lightPalette,
      AppAccent.steelBlue =>
        isDark ? steelBlueDarkPalette : steelBlueLightPalette,
    };

/// The design values from section 13.3 of the PRD, in the current palette.
abstract final class RangaColors {
  static RangaPalette _palette = lightPalette;

  /// Changes every color. [AppTheme] does this, and rebuilds the app.
  static void use(RangaPalette palette) => _palette = palette;

  static bool get isDark => _palette.isDark;
  static AppAccent get accent => _palette.accent;

  static Color get primary => _palette.primary;
  static Color get primaryFill => _palette.primaryFill;
  static Color get onPrimary => _palette.onPrimary;
  static Color get darkEvergreen => _palette.darkEvergreen;
  static Color get stackMiddle => _palette.stackMiddle;
  static Color get stackBack => _palette.stackBack;
  static Color get iconTint => _palette.iconTint;
  static Color get peekBlue => _palette.peekBlue;
  static Color get peekLilac => _palette.peekLilac;
  static Color get background => _palette.background;
  static Color get surface => _palette.background;
  static Color get text => _palette.text;
  static Color get secondaryText => _palette.secondaryText;
  static Color get positive => _palette.positive;
  static Color get border => _palette.border;
  static Color get error => _palette.error;
  static Color get warningSurface => _palette.warningSurface;
  static Color get warningText => _palette.warningText;

  // Decorative colors follow the accent; financial status colors keep their meaning.
  static Color get heroShapeLight => accent == AppAccent.steelBlue
      ? const Color(0xFF5B9CC5)
      : const Color(0xFF2E8B45);
  static Color get heroShapeDark => accent == AppAccent.steelBlue
      ? const Color(0xFF35648A)
      : const Color(0xFF1C7A45);
  static const Color assetCircle = Color(0xFF8FE0A0);
  static const Color assetCircleInk = Color(0xFF073D2C);
  static const Color liabilityCircle = Color(0xFFF7B9B5);
  static const Color liabilityCircleInk = Color(0xFFA3312A);
  static const Color favoriteStar = Color(0xFFE0A526);

  // The main button of the bottom bar while its screen is open.
  static Color get mainActionSelected => accent == AppAccent.steelBlue
      ? const Color(0xFFC0D9EB)
      : const Color(0xFFA9EEC8);
  static Color get mainActionInk => accent == AppAccent.steelBlue
      ? const Color(0xFF173B56)
      : const Color(0xFF0B4F3A);
}

abstract final class RangaSpacing {
  static const double fine = 4;
  static const double base = 8;
  static const double screen = 16;
  static const double buttonHeight = 56;
  static const double cardRadius = 20;
  static const double smallRadius = 14;
}

/// The status bar's icons, in a color that shows on the background.
SystemUiOverlayStyle rangaOverlayStyle() =>
    RangaColors.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

ThemeData buildRangaTheme() {
  final isDark = RangaColors.isDark;
  final scheme = ColorScheme.fromSeed(
    brightness: isDark ? Brightness.dark : Brightness.light,
    seedColor: RangaColors.primary,
    primary: RangaColors.primary,
    onPrimary: RangaColors.onPrimary,
    surface: RangaColors.surface,
    onSurface: RangaColors.text,
    onSurfaceVariant: RangaColors.secondaryText,
    // Controls such as an off switch draw with this, so it has to stay visible.
    outline: RangaColors.secondaryText,
    outlineVariant: RangaColors.border,
    error: RangaColors.error,
    // Menus and pickers would otherwise get a tint from the seed colour.
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: RangaColors.surface,
    surfaceContainerLow: RangaColors.surface,
    surfaceContainer: RangaColors.surface,
    surfaceContainerHigh: RangaColors.surface,
    // The dark set from the seed color is tinted green, and these aren't.
    surfaceContainerHighest: isDark ? RangaColors.iconTint : null,
    surfaceDim: isDark ? RangaColors.surface : null,
    surfaceBright: isDark ? RangaColors.iconTint : null,
    secondaryContainer: isDark ? RangaColors.iconTint : null,
    onSecondaryContainer: isDark ? RangaColors.text : null,
    inverseSurface: isDark ? RangaColors.text : null,
    onInverseSurface: isDark ? RangaColors.background : null,
  );

  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
  );
  // The design is flat, so what floats is set apart by a border, not a shadow.
  final floatingShape = shape.copyWith(
    side: BorderSide(color: RangaColors.border),
  );
  const buttonSize = Size(double.infinity, RangaSpacing.buttonHeight);
  OutlineInputBorder inputBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
    borderSide: BorderSide(color: color),
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: RangaColors.background,
    appBarTheme: AppBarTheme(
      backgroundColor: RangaColors.background,
      foregroundColor: RangaColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: rangaOverlayStyle(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: RangaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: RangaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: RangaColors.border),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(RangaSpacing.cardRadius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: RangaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: RangaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    snackBarTheme: const SnackBarThemeData(elevation: 0),
    cardTheme: CardThemeData(
      color: RangaColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: floatingShape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        backgroundColor: RangaColors.primaryFill,
        foregroundColor: Colors.white,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        foregroundColor: RangaColors.text,
        side: BorderSide(color: RangaColors.border),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: RangaColors.primaryFill,
      foregroundColor: Colors.white,
      elevation: 0,
      highlightElevation: 0,
      shape: shape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      errorMaxLines: 3,
      filled: true,
      fillColor: RangaColors.surface,
      border: inputBorder(RangaColors.border),
      enabledBorder: inputBorder(RangaColors.border),
      focusedBorder: inputBorder(RangaColors.primary),
      errorBorder: inputBorder(RangaColors.error),
      focusedErrorBorder: inputBorder(RangaColors.error),
    ),
    dividerTheme: DividerThemeData(color: RangaColors.border, space: 1),
  );
}
