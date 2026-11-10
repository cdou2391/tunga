import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/ranga_app.dart';
import 'package:ranga/app/ranga_nav_bar.dart';
import 'package:ranga/onboarding/onboarding_screen.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/updates/app_updates.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_restarter.dart';
import '../support/fake_app_theme.dart';
import '../support/test_database.dart';
import '../support/fake_updater.dart';

class _Done implements OnboardingStore {
  @override
  Future<bool> isDone() async => true;
  @override
  Future<void> markDone() async {}
}

void main() {
  testWidgets('launch check never blocks Home, navigation, or resume', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    final backend = FakeUpdater()..checkGate = Completer<void>();
    final updates = AppUpdates(backend);
    addTearDown(updates.dispose);
    final theme = AppTheme(store: FakeAppThemeStore());
    addTearDown(theme.dispose);
    addTearDown(() => RangaColors.use(lightPalette));
    await tester.pumpWidget(
      RangaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _Done(),
        splashMinimum: Duration.zero,
        updates: updates,
        appTheme: theme,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Net worth'), findsOneWidget);
    expect(backend.checks, 1);
    await tester.tap(
      find.descendant(
        of: find.byType(RangaNavBar),
        matching: find.text('More'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Profile'), findsOneWidget);
    await theme.setDark(true);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(backend.checks, 1);
    backend.checkGate!.complete();
    await tester.pumpAndSettle();
    expect(backend.downloads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home shows a dismissible ready notice without a dialog', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    final backend = FakeUpdater()..next = const Patch(number: 2);
    final updates = AppUpdates(backend);
    addTearDown(updates.dispose);
    final restarter = FakeAppRestarter();
    await tester.pumpWidget(
      RangaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _Done(),
        splashMinimum: Duration.zero,
        updates: updates,
        restarter: restarter,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Update ready'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(restarter.restarts, 0);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Update ready'), findsNothing);
    expect(updates.state, AppUpdateState.restartRequired);
    expect(restarter.restarts, 0);
    expect(backend.checks, 0);
  });
}
