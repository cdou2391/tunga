import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/theme/ranga_theme.dart';

void main() {
  final theme = buildRangaTheme();

  test('the background and the elements are the same white', () {
    expect(RangaColors.surface, RangaColors.background);
    expect(theme.scaffoldBackgroundColor, RangaColors.background);
    expect(theme.cardTheme.color, RangaColors.background);
    expect(theme.dialogTheme.backgroundColor, RangaColors.background);
    expect(theme.bottomSheetTheme.backgroundColor, RangaColors.background);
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
    expect(theme.navigationBarTheme.elevation, 0);
    expect(theme.floatingActionButtonTheme.elevation, 0);
  });
}
