import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'ranga_theme.dart';

/// Remembers whether dark mode is on.
abstract class AppThemeStore {
  Future<bool> isDark();

  Future<void> setDark(bool isDark);
}

class SecureAppThemeStore implements AppThemeStore {
  const SecureAppThemeStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'ranga_dark_mode_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isDark() async => await _storage.read(key: _key) == 'yes';

  @override
  Future<void> setDark(bool isDark) =>
      _storage.write(key: _key, value: isDark ? 'yes' : 'no');
}

/// Whether the app is light or dark. It starts light.
class AppTheme extends ChangeNotifier {
  AppTheme({this.store = const SecureAppThemeStore()});

  final AppThemeStore store;

  bool get isDark => RangaColors.isDark;

  /// Applies the saved choice. Without one, or if it can't be read, it's light.
  Future<void> load() async {
    try {
      _apply(await store.isDark());
    } on Exception {
      _apply(false);
    }
  }

  Future<void> setDark(bool isDark) async {
    _apply(isDark);
    try {
      await store.setDark(isDark);
    } on Exception {
      // It still applies until the app closes.
    }
  }

  void _apply(bool isDark) {
    RangaColors.use(isDark ? darkPalette : lightPalette);
    notifyListeners();
  }
}
