import 'package:ranga/theme/app_theme.dart';

class FakeAppThemeStore implements AppThemeStore {
  bool dark = false;
  bool failsOnRead = false;
  bool failsOnWrite = false;

  @override
  Future<bool> isDark() async {
    if (failsOnRead) throw Exception('storage');
    return dark;
  }

  @override
  Future<void> setDark(bool isDark) async {
    if (failsOnWrite) throw Exception('storage');
    dark = isDark;
  }
}
