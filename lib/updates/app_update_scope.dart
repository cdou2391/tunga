import 'package:flutter/widgets.dart';

import 'app_restart.dart';
import 'app_updates.dart';

class AppUpdateScope extends InheritedWidget {
  const AppUpdateScope({
    super.key,
    required this.updates,
    required this.restarter,
    required super.child,
  });

  final AppUpdates updates;
  final AppRestarter restarter;

  static AppUpdateScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppUpdateScope>();

  @override
  bool updateShouldNotify(AppUpdateScope oldWidget) =>
      updates != oldWidget.updates || restarter != oldWidget.restarter;
}
