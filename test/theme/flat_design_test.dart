import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/theme/tunga_theme.dart';

void main() {
  final theme = buildTungaTheme();

  test('the background and the elements are the same white', () {
    expect(TungaColors.surface, TungaColors.background);
    expect(theme.scaffoldBackgroundColor, TungaColors.background);
    expect(theme.cardTheme.color, TungaColors.background);
    expect(theme.dialogTheme.backgroundColor, TungaColors.background);
    expect(theme.bottomSheetTheme.backgroundColor, TungaColors.background);
  });

  test('nothing has a shadow', () {
    expect(theme.cardTheme.elevation, 0);
    expect(theme.appBarTheme.elevation, 0);
    expect(theme.appBarTheme.scrolledUnderElevation, 0);
    expect(theme.dialogTheme.elevation, 0);
    expect(theme.bottomSheetTheme.elevation, 0);
    expect(theme.bottomSheetTheme.modalElevation, 0);
    expect(theme.popupMenuTheme.elevation, 0);
    expect(theme.datePickerTheme.elevation, 0);
    expect(theme.snackBarTheme.elevation, 0);
    expect(theme.floatingActionButtonTheme.elevation, 0);
  });
}
