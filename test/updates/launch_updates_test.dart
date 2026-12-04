import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/tunga_app.dart';
import 'package:tunga/app/tunga_nav_bar.dart';
import 'package:tunga/onboarding/onboarding_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/updates/app_updates.dart';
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

  @override
  Future<bool> wasRestored() async => false;

  @override
  Future<void> markRestored() async {}

  @override
  Future<OnboardingCheckpoint?> checkpoint() async => null;

  @override
  Future<void> saveCheckpoint(OnboardingCheckpoint at) async {}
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
    addTearDown(() => TungaColors.use(lightPalette));
    await tester.pumpWidget(
      TungaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _Done(),
        splashMinimum: Duration.zero,
        updates: updates,
        appTheme: theme,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your money\nstarts here.'), findsOneWidget);
    expect(backend.checks, 1);
    await tester.tap(
      find.descendant(
        of: find.byType(TungaNavBar),
        matching: find.text('More'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('MONEY'), findsOneWidget);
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
      TungaApp(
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
