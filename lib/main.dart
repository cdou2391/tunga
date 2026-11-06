import 'package:flutter/material.dart';

import 'app/ranga_app.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before the first frame, so the app doesn't start in the wrong colors.
  final appTheme = AppTheme();
  await appTheme.load();
  runApp(RangaApp(appTheme: appTheme));
}
