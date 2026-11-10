import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

class FakeAppThemeStore implements AppThemeStore {
  bool dark = false;
  bool failsOnRead = false;
  bool failsOnWrite = false;
  AppAccent accent = AppAccent.green;
  bool failsOnAccentRead = false;

  @override
  Future<AppAccent> readAccent() async {
    if (failsOnAccentRead) throw Exception('storage');
    return accent;
  }

  @override
  Future<void> setAccent(AppAccent value) async {
    if (failsOnWrite) throw Exception('storage');
    accent = value;
  }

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
