import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum AppAccent {
  green('Green'),
  steelBlue('Steel blue'),
  brass('Brass');

  const AppAccent(this.label);
  final String label;
}

/// One complete set of the app's colors.
class TungaPalette {
  const TungaPalette({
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
    required this.card,
    required this.raised,
    required this.navSurface,
    required this.tertiaryText,
    required this.softText,
    required this.segmentSelected,
    this.onPrimaryFill = Colors.white,
    this.accent = AppAccent.green,
  });

  final bool isDark;
  final AppAccent accent;

  /// The accent, for icons, the currency prefix, selected outlines and links.
  final Color primary;

  /// For the one filled button on a screen, with [onPrimaryFill] on top.
  final Color primaryFill;
  final Color onPrimaryFill;
  final Color onPrimary;
  final Color darkEvergreen;
  final Color stackMiddle;
  final Color stackBack;

  /// Icon tiles.
  final Color iconTint;
  final Color peekBlue;
  final Color peekLilac;

  /// The ground every screen sits on.
  final Color background;

  /// Raised cards: the account card, Pay's From/To group, the segmented track.
  final Color card;

  /// Avatars, selected chips and the selected day.
  final Color raised;

  /// The floating bottom bar, drawn slightly see-through.
  final Color navSurface;
  final Color text;
  final Color secondaryText;

  /// Captions, disabled items and future days.
  final Color tertiaryText;

  /// Chip and action labels.
  final Color softText;
  final Color segmentSelected;
  final Color positive;

  /// Hairlines and outlines.
  final Color border;
  final Color error;
  final Color warningSurface;
  final Color warningText;
}

// Dark neutrals, the same for every accent.
const Color _darkGround = Color(0xFF0B0D0C);
const Color _darkCard = Color(0xFF141716);
const Color _darkTile = Color(0xFF161A18);
const Color _darkRaised = Color(0xFF1B1F1D);
const Color _darkNav = Color(0xF5181C1A);
const Color _darkHairline = Color(0x17FFFFFF);
const Color _darkText = Color(0xFFF1EFE8);
const Color _darkSecondary = Color(0xFFA6A89F);
const Color _darkTertiary = Color(0xFF8F928A);
const Color _darkSoft = Color(0xFFD9D8D0);
const Color _darkSegment = Color(0xFF2A302D);
const Color _darkPositive = Color(0xFF8FD3AE);

// Light neutrals, the same for every accent.
const Color _lightGround = Color(0xFFFAF9F6);
const Color _lightCard = Color(0xFFF1EFEA);
const Color _lightRaised = Color(0xFFE8E6E0);
const Color _lightNav = Color(0xF5F1EFEA);
const Color _lightHairline = Color(0x17000000);
const Color _lightText = Color(0xFF14241D);
const Color _lightSecondary = Color(0xFF5F6A63);
const Color _lightTertiary = Color(0xFF63675F);
const Color _lightSegment = Color(0xFFE2E0DA);

const TungaPalette lightPalette = TungaPalette(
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
  background: _lightGround,
  card: _lightCard,
  raised: _lightRaised,
  navSurface: _lightNav,
  text: _lightText,
  secondaryText: _lightSecondary,
  tertiaryText: _lightTertiary,
  softText: _lightText,
  segmentSelected: _lightSegment,
  positive: Color(0xFF107048),
  border: _lightHairline,
  error: Color(0xFFA3312A),
  warningSurface: Color(0xFFFBF1DC),
  warningText: Color(0xFF6B4A0B),
);

const TungaPalette darkPalette = TungaPalette(
  isDark: true,
  primary: Color(0xFF6FD0A3),
  primaryFill: Color(0xFF6FD0A3),
  onPrimaryFill: Color(0xFF06291C),
  onPrimary: Color(0xFF06291C),
  darkEvergreen: Color(0xFF0B4F3A),
  stackMiddle: Color(0xFF2F5A48),
  stackBack: Color(0xFF1E3A2E),
  iconTint: _darkTile,
  peekBlue: _darkRaised,
  peekLilac: _darkCard,
  background: _darkGround,
  card: _darkCard,
  raised: _darkRaised,
  navSurface: _darkNav,
  text: _darkText,
  secondaryText: _darkSecondary,
  tertiaryText: _darkTertiary,
  softText: _darkSoft,
  segmentSelected: _darkSegment,
  positive: _darkPositive,
  border: _darkHairline,
  error: Color(0xFFF08A83),
  warningSurface: Color(0xFF3A2E12),
  warningText: Color(0xFFF0D08A),
);

const TungaPalette steelBlueLightPalette = TungaPalette(
  isDark: false,
  accent: AppAccent.steelBlue,
  primary: Color(0xFF30668F),
  primaryFill: Color(0xFF32658E),
  onPrimary: Colors.white,
  darkEvergreen: Color(0xFF173D59),
  stackMiddle: Color(0xFF8EADC4),
  stackBack: Color(0xFFCCDBE6),
  iconTint: Color(0xFFE5EFF6),
  peekBlue: Color(0xFFE8F0FB),
  peekLilac: Color(0xFFF1E9F6),
  background: _lightGround,
  card: _lightCard,
  raised: _lightRaised,
  navSurface: _lightNav,
  text: _lightText,
  secondaryText: _lightSecondary,
  tertiaryText: _lightTertiary,
  softText: _lightText,
  segmentSelected: _lightSegment,
  positive: Color(0xFF107048),
  border: _lightHairline,
  error: Color(0xFFA3312A),
  warningSurface: Color(0xFFFBF1DC),
  warningText: Color(0xFF6B4A0B),
);

const TungaPalette steelBlueDarkPalette = TungaPalette(
  isDark: true,
  accent: AppAccent.steelBlue,
  primary: Color(0xFF8DB9DD),
  primaryFill: Color(0xFF8DB9DD),
  onPrimaryFill: Color(0xFF0B263B),
  onPrimary: Color(0xFF0B263B),
  darkEvergreen: Color(0xFF193F5E),
  stackMiddle: Color(0xFF36536A),
  stackBack: Color(0xFF243D50),
  iconTint: _darkTile,
  peekBlue: _darkRaised,
  peekLilac: _darkCard,
  background: _darkGround,
  card: _darkCard,
  raised: _darkRaised,
  navSurface: _darkNav,
  text: _darkText,
  secondaryText: _darkSecondary,
  tertiaryText: _darkTertiary,
  softText: _darkSoft,
  segmentSelected: _darkSegment,
  positive: _darkPositive,
  border: _darkHairline,
  error: Color(0xFFF08A83),
  warningSurface: Color(0xFF3A2E12),
  warningText: Color(0xFFF0D08A),
);

/// Brass on light: a deeper brass for text and icons, so it stays readable.
const TungaPalette brassLightPalette = TungaPalette(
  isDark: false,
  accent: AppAccent.brass,
  primary: Color(0xFF7D5F17),
  primaryFill: Color(0xFFD4B36A),
  onPrimaryFill: Color(0xFF15120A),
  onPrimary: Colors.white,
  darkEvergreen: Color(0xFF4A3A12),
  stackMiddle: Color(0xFFC9B48A),
  stackBack: Color(0xFFE6DCC6),
  iconTint: Color(0xFFF2ECDD),
  peekBlue: Color(0xFFE8F0FB),
  peekLilac: Color(0xFFF1E9F6),
  background: _lightGround,
  card: _lightCard,
  raised: _lightRaised,
  navSurface: _lightNav,
  text: _lightText,
  secondaryText: _lightSecondary,
  tertiaryText: _lightTertiary,
  softText: _lightText,
  segmentSelected: _lightSegment,
  positive: Color(0xFF107048),
  border: _lightHairline,
  error: Color(0xFFA3312A),
  warningSurface: Color(0xFFFBF1DC),
  warningText: Color(0xFF6B4A0B),
);

/// The mockups' palette: brass on near-black.
const TungaPalette brassDarkPalette = TungaPalette(
  isDark: true,
  accent: AppAccent.brass,
  primary: Color(0xFFD4B36A),
  primaryFill: Color(0xFFD4B36A),
  onPrimaryFill: Color(0xFF15120A),
  onPrimary: Color(0xFF15120A),
  darkEvergreen: Color(0xFF3A3220),
  stackMiddle: Color(0xFF4A4232),
  stackBack: Color(0xFF2C281F),
  iconTint: _darkTile,
  peekBlue: _darkRaised,
  peekLilac: _darkCard,
  background: _darkGround,
  card: _darkCard,
  raised: _darkRaised,
  navSurface: _darkNav,
  text: _darkText,
  secondaryText: _darkSecondary,
  tertiaryText: _darkTertiary,
  softText: _darkSoft,
  segmentSelected: _darkSegment,
  positive: _darkPositive,
  border: _darkHairline,
  error: Color(0xFFF08A83),
  warningSurface: Color(0xFF3A2E12),
  warningText: Color(0xFFF0D08A),
);

TungaPalette paletteFor({required bool isDark, required AppAccent accent}) =>
    switch (accent) {
      AppAccent.green => isDark ? darkPalette : lightPalette,
      AppAccent.steelBlue =>
        isDark ? steelBlueDarkPalette : steelBlueLightPalette,
      AppAccent.brass => isDark ? brassDarkPalette : brassLightPalette,
    };

/// The design values from section 13.3 of the PRD, in the current palette.
abstract final class TungaColors {
  static TungaPalette _palette = lightPalette;

  /// Changes every color. [AppTheme] does this, and rebuilds the app.
  static void use(TungaPalette palette) => _palette = palette;

  static bool get isDark => _palette.isDark;
  static AppAccent get accent => _palette.accent;

  static Color get primary => _palette.primary;
  static Color get primaryFill => _palette.primaryFill;
  static Color get onPrimaryFill => _palette.onPrimaryFill;
  static Color get onPrimary => _palette.onPrimary;
  static Color get card => _palette.card;
  static Color get raised => _palette.raised;
  static Color get navSurface => _palette.navSurface;
  static Color get tertiaryText => _palette.tertiaryText;
  static Color get softText => _palette.softText;
  static Color get segmentSelected => _palette.segmentSelected;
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

  /// A text field's outline. Unlike a hairline it marks where to type, so it
  /// stands out at least 3:1 from what's behind it.
  static Color get fieldBorder =>
      isDark ? const Color(0xFF666B66) : const Color(0xFF868A83);
  static Color get error => _palette.error;
  static Color get warningSurface => _palette.warningSurface;
  static Color get warningText => _palette.warningText;

  // Decorative colors follow the accent; financial status colors keep their meaning.
  static Color get heroShapeLight => switch (accent) {
    AppAccent.steelBlue => const Color(0xFF5B9CC5),
    AppAccent.brass => const Color(0xFFB8955A),
    AppAccent.green => const Color(0xFF2E8B45),
  };
  static Color get heroShapeDark => switch (accent) {
    AppAccent.steelBlue => const Color(0xFF35648A),
    AppAccent.brass => const Color(0xFF8C6E3A),
    AppAccent.green => const Color(0xFF1C7A45),
  };
  static const Color assetCircle = Color(0xFF8FE0A0);
  static const Color assetCircleInk = Color(0xFF073D2C);
  static const Color liabilityCircle = Color(0xFFF7B9B5);
  static const Color liabilityCircleInk = Color(0xFFA3312A);
  static const Color favoriteStar = Color(0xFFE0A526);

  // The main button of the bottom bar while its screen is open.
  static Color get mainActionSelected => switch (accent) {
    AppAccent.steelBlue => const Color(0xFFC0D9EB),
    AppAccent.brass => const Color(0xFFEBDDB8),
    AppAccent.green => const Color(0xFFA9EEC8),
  };
  static Color get mainActionInk => switch (accent) {
    AppAccent.steelBlue => const Color(0xFF173B56),
    AppAccent.brass => const Color(0xFF3A2E10),
    AppAccent.green => const Color(0xFF0B4F3A),
  };
}

abstract final class TungaSpacing {
  static const double fine = 4;
  static const double base = 8;
  static const double screen = 16;

  /// The side margin of Home, Pay, Activity and More.
  static const double gutter = 22;
  static const double buttonHeight = 56;
  static const double cardRadius = 20;
  static const double smallRadius = 14;

  /// Icon tiles in rows and quick actions.
  static const double tileRadius = 16;

  /// The smallest a tap target can be.
  static const double tapTarget = 44;

  /// The smallest area that answers a finger, as Android asks. A control can
  /// look smaller, as [tapTarget], with the space around it still answering.
  static const double touchTarget = 48;

  /// The floating bottom bar: its inset from the screen edges, and height.
  static const double navInset = 14;
  static const double navHeight = 64;

  /// How far content scrolls clear of the floating bar.
  static const double navClearance = navHeight + navInset + base;

  /// Room at the end of a list for the floating add button and its margin.
  static const double fabClearance = buttonHeight + screen * 2;
}

/// The two typefaces: Space Grotesk for headings and large figures, Inter for
/// everything else, with figures that line up.
abstract final class TungaFonts {
  static const String display = 'Space Grotesk';
  static const String body = 'Inter';
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];
}

/// The type styles the redesigned screens use, in the current palette.
abstract final class TungaText {
  static TextStyle get screenTitle => TextStyle(
    fontFamily: TungaFonts.display,
    fontSize: 26,
    fontWeight: FontWeight.w600,
    color: TungaColors.text,
  );

  static TextStyle get sectionTitle => TextStyle(
    fontFamily: TungaFonts.display,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: TungaColors.text,
  );

  /// Net worth on Home.
  static TextStyle get hero => TextStyle(
    fontFamily: TungaFonts.display,
    fontSize: 52,
    fontWeight: FontWeight.w600,
    height: 1.05,
    letterSpacing: -1,
    color: TungaColors.text,
    fontFeatures: TungaFonts.tabular,
  );

  /// The amount being typed on Pay.
  static TextStyle get amount => TextStyle(
    fontFamily: TungaFonts.display,
    fontSize: 44,
    fontWeight: FontWeight.w600,
    height: 1.05,
    color: TungaColors.text,
    fontFeatures: TungaFonts.tabular,
  );

  /// The small accent currency beside a large figure.
  static TextStyle get currencyPrefix => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: TungaColors.primary,
  );

  static TextStyle get keypad => TextStyle(
    fontFamily: TungaFonts.display,
    fontSize: 26,
    fontWeight: FontWeight.w500,
    color: TungaColors.text,
  );

  /// Initials in an avatar.
  static TextStyle get initials => TextStyle(
    fontFamily: TungaFonts.display,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: TungaColors.softText,
  );

  /// Uppercase labels such as NET WORTH and YESTERDAY.
  static TextStyle get overline => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 11 * 0.08,
    color: TungaColors.secondaryText,
  );

  static TextStyle get body => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: TungaColors.text,
    fontFeatures: TungaFonts.tabular,
  );

  static TextStyle get bodySmall => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: TungaColors.secondaryText,
    fontFeatures: TungaFonts.tabular,
  );

  /// Amounts in rows and summaries.
  static TextStyle get figure => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: TungaColors.text,
    fontFeatures: TungaFonts.tabular,
  );

  static TextStyle get caption => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: TungaColors.secondaryText,
    fontFeatures: TungaFonts.tabular,
  );

  /// Chip and action labels.
  static TextStyle get chip => TextStyle(
    fontFamily: TungaFonts.body,
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: TungaColors.softText,
    fontFeatures: TungaFonts.tabular,
  );
}

/// The status bar's icons, in a color that shows on the background.
SystemUiOverlayStyle tungaOverlayStyle() =>
    TungaColors.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

ThemeData buildTungaTheme() {
  final isDark = TungaColors.isDark;
  final scheme = ColorScheme.fromSeed(
    brightness: isDark ? Brightness.dark : Brightness.light,
    seedColor: TungaColors.primary,
    primary: TungaColors.primary,
    onPrimary: TungaColors.onPrimary,
    surface: TungaColors.surface,
    onSurface: TungaColors.text,
    onSurfaceVariant: TungaColors.secondaryText,
    // Controls such as an off switch draw with this, so it has to stay visible.
    outline: TungaColors.secondaryText,
    outlineVariant: TungaColors.border,
    error: TungaColors.error,
    // Menus and pickers would otherwise get a tint from the seed colour.
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: TungaColors.surface,
    surfaceContainerLow: TungaColors.surface,
    surfaceContainer: TungaColors.surface,
    surfaceContainerHigh: TungaColors.surface,
    // The dark set from the seed color is tinted green, and these aren't.
    surfaceContainerHighest: isDark ? TungaColors.iconTint : null,
    surfaceDim: isDark ? TungaColors.surface : null,
    surfaceBright: isDark ? TungaColors.iconTint : null,
    secondaryContainer: isDark ? TungaColors.iconTint : null,
    onSecondaryContainer: isDark ? TungaColors.text : null,
    inverseSurface: isDark ? TungaColors.text : null,
    onInverseSurface: isDark ? TungaColors.background : null,
  );

  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
  );
  // The design is flat, so what floats is set apart by a border, not a shadow.
  final floatingShape = shape.copyWith(
    side: BorderSide(color: TungaColors.border),
  );
  const buttonSize = Size(double.infinity, TungaSpacing.buttonHeight);
  OutlineInputBorder inputBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
    borderSide: BorderSide(color: color),
  );

  final theme = ThemeData(
    colorScheme: scheme,
    // Every screen opens and closes the same way.
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const TungaPageTransitions(),
      },
    ),
    fontFamily: TungaFonts.body,
    scaffoldBackgroundColor: TungaColors.background,
    appBarTheme: AppBarTheme(
      backgroundColor: TungaColors.background,
      foregroundColor: TungaColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: tungaOverlayStyle(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: TungaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: TungaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: TungaColors.border),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(TungaSpacing.cardRadius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: TungaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: TungaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    snackBarTheme: const SnackBarThemeData(elevation: 0),
    cardTheme: CardThemeData(
      color: TungaColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: floatingShape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        backgroundColor: TungaColors.primaryFill,
        foregroundColor: TungaColors.onPrimaryFill,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        foregroundColor: TungaColors.text,
        side: BorderSide(color: TungaColors.border),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: TungaColors.primaryFill,
      foregroundColor: TungaColors.onPrimaryFill,
      elevation: 0,
      highlightElevation: 0,
      shape: shape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      errorMaxLines: 3,
      filled: true,
      fillColor: TungaColors.surface,
      border: inputBorder(TungaColors.fieldBorder),
      enabledBorder: inputBorder(TungaColors.fieldBorder),
      focusedBorder: inputBorder(TungaColors.primary),
      errorBorder: inputBorder(TungaColors.error),
      focusedErrorBorder: inputBorder(TungaColors.error),
    ),
    dividerTheme: DividerThemeData(color: TungaColors.border, space: 1),
  );
  // Headings in Space Grotesk; figures line up everywhere.
  TextStyle? display(TextStyle? style) => style?.copyWith(
    fontFamily: TungaFonts.display,
    fontFeatures: TungaFonts.tabular,
  );
  TextStyle? tabular(TextStyle? style) =>
      style?.copyWith(fontFeatures: TungaFonts.tabular);
  final text = theme.textTheme;
  return theme.copyWith(
    textTheme: text.copyWith(
      displayLarge: display(text.displayLarge),
      displayMedium: display(text.displayMedium),
      displaySmall: display(text.displaySmall),
      headlineLarge: display(text.headlineLarge),
      headlineMedium: display(text.headlineMedium),
      headlineSmall: display(text.headlineSmall),
      titleLarge: tabular(text.titleLarge),
      titleMedium: tabular(text.titleMedium),
      titleSmall: tabular(text.titleSmall),
      bodyLarge: tabular(text.bodyLarge),
      bodyMedium: tabular(text.bodyMedium),
      bodySmall: tabular(text.bodySmall),
      labelLarge: tabular(text.labelLarge),
      labelMedium: tabular(text.labelMedium),
      labelSmall: tabular(text.labelSmall),
    ),
  );
}

/// A screen opening slides in from the right as it fades in, while the one
/// behind eases left; closing plays it back. With animations off, screens
/// change at once.
class TungaPageTransitions extends PageTransitionsBuilder {
  const TungaPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final into = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final behind = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween(
        begin: Offset.zero,
        end: const Offset(-0.06, 0),
      ).animate(behind),
      child: FadeTransition(
        opacity: into,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.12, 0),
            end: Offset.zero,
          ).animate(into),
          child: child,
        ),
      ),
    );
  }
}
