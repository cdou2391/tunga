import 'package:flutter/material.dart';

/// The design values from section 13.3 of the PRD.
abstract final class RangaColors {
  static const Color primary = Color(0xFF006747);
  static const Color darkEvergreen = Color(0xFF073D2C);
  static const Color stackMiddle = Color(0xFF6FA88F);
  static const Color stackBack = Color(0xFFB9D6C7);
  static const Color iconTint = Color(0xFFE6F2EC);
  static const Color heroShapeLight = Color(0xFF2E8B45);
  static const Color heroShapeDark = Color(0xFF1C7A45);
  static const Color assetCircle = Color(0xFF8FE0A0);
  static const Color liabilityCircle = Color(0xFFF7B9B5);
  static const Color peekBlue = Color(0xFFE8F0FB);
  static const Color peekLilac = Color(0xFFF1E9F6);
  static const Color favoriteStar = Color(0xFFE0A526);
  static const Color background = Color(0xFFFAF9F6);
  static const Color surface = background;
  static const Color text = Color(0xFF14241D);
  static const Color secondaryText = Color(0xFF66736B);
  static const Color positive = Color(0xFF137B51);
  static const Color border = Color(0xFFEFEDE8);
  static const Color error = Color(0xFFA3312A);
  static const Color warningSurface = Color(0xFFFBF1DC);
  static const Color warningText = Color(0xFF6B4A0B);
}

abstract final class RangaSpacing {
  static const double fine = 4;
  static const double base = 8;
  static const double screen = 16;
  static const double buttonHeight = 56;
  static const double cardRadius = 20;
  static const double smallRadius = 14;
}

ThemeData buildRangaTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: RangaColors.primary,
    primary: RangaColors.primary,
    onPrimary: Colors.white,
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
  );

  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
  );
  // The design is flat, so what floats is set apart by a border, not a shadow.
  final floatingShape = shape.copyWith(
    side: const BorderSide(color: RangaColors.border),
  );
  const buttonSize = Size(double.infinity, RangaSpacing.buttonHeight);
  OutlineInputBorder inputBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
    borderSide: BorderSide(color: color),
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: RangaColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: RangaColors.background,
      foregroundColor: RangaColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: RangaColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: floatingShape,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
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
      style: FilledButton.styleFrom(minimumSize: buttonSize, shape: shape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        shape: shape,
        foregroundColor: RangaColors.text,
        side: const BorderSide(color: RangaColors.border),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: RangaColors.primary,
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
    dividerTheme: const DividerThemeData(color: RangaColors.border, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      height: 64,
      backgroundColor: RangaColors.background,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? RangaColors.primary
              : RangaColors.secondaryText,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: RangaColors.primary,
              )
            : const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: RangaColors.secondaryText,
              ),
      ),
    ),
  );
}
