import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'tunga_theme.dart';

/// Remembers the brightness and accent independently.
abstract class AppThemeStore {
  Future<bool> isDark();

  Future<void> setDark(bool isDark);

  Future<AppAccent> readAccent();
  Future<void> setAccent(AppAccent accent);
}

class SecureAppThemeStore implements AppThemeStore {
  const SecureAppThemeStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'tunga_dark_mode_v1';
  static const String _accentKey = 'tunga_accent_v1';

  final FlutterSecureStorage _storage;

  /// Also tells Android, so a choice made before it was told matches too.
  @override
  Future<bool> isDark() async {
    final isDark = await _storage.read(key: _key) == 'yes';
    await _matchLaunchScreen(isDark);
    return isDark;
  }

  @override
  Future<void> setDark(bool isDark) async {
    await _matchLaunchScreen(isDark);
    await _storage.write(key: _key, value: isDark ? 'yes' : 'no');
  }

  @override
  Future<AppAccent> readAccent() async {
    final saved = await _storage.read(key: _accentKey);
    return AppAccent.values.where((a) => a.name == saved).firstOrNull ??
        AppAccent.green;
  }

  @override
  Future<void> setAccent(AppAccent accent) =>
      _storage.write(key: _accentKey, value: accent.name);
}

/// Applies the saved brightness and accent. Defaults to light mode and green.
class AppTheme extends ChangeNotifier {
  AppTheme({this.store = const SecureAppThemeStore()});

  final AppThemeStore store;

  bool get isDark => TungaColors.isDark;
  AppAccent get accent => TungaColors.accent;

  /// Applies the saved choice. Without one, or if it can't be read, it's light.
  Future<void> load() async {
    var dark = false;
    var savedAccent = AppAccent.green;
    try {
      dark = await store.isDark();
    } on Exception {
      // Keep the light default if this preference can't be read.
    }
    try {
      savedAccent = await store.readAccent();
    } on Exception {
      // A missing accent must not discard the saved brightness.
    }
    _apply(dark, savedAccent);
  }

  Future<void> setDark(bool isDark) async {
    _apply(isDark, accent);
    try {
      await store.setDark(isDark);
    } on Exception {
      // It still applies until the app closes.
    }
  }

  Future<void> setAccent(AppAccent accent) async {
    _apply(isDark, accent);
    try {
      await store.setAccent(accent);
    } on Exception {
      // Like dark mode, it still applies until the app closes.
    }
  }

  void _apply(bool isDark, AppAccent accent) {
    TungaColors.use(paletteFor(isDark: isDark, accent: accent));
    notifyListeners();
  }
}

const MethodChannel _theme = MethodChannel('tech.corecrest.tunga/theme');

/// Tells Android whether tunga is dark, so its launch screen, shown before
/// the app can draw, matches next time. Android 12 and later only.
Future<void> _matchLaunchScreen(bool isDark) async {
  try {
    await _theme.invokeMethod<void>('setDark', isDark);
  } on Exception {
    // Not on Android, or too old: the launch screen follows the phone.
  }
}
