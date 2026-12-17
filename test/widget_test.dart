import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/tunga_app.dart';
import 'package:tunga/app/tunga_nav_bar.dart';
import 'package:tunga/backup/backup.dart' show restoredSettings;
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/onboarding/onboarding_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:sqlite3/sqlite3.dart';

import 'app/app_shell_test.dart' show FakePrivacyStore;
import 'support/fake_app_lock.dart';
import 'support/fake_app_theme.dart';
import 'support/test_database.dart';

class _SetupDone implements OnboardingStore {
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
  testWidgets('opens the database, then shows Home', (tester) async {
    final database = TestDatabase();
    addTearDown(database.dispose);

    await tester.pumpWidget(
      TungaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _SetupDone(),
        whatsNew: null,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your money\nstarts here.'), findsOneWidget);
    expect(find.text('Add an account'), findsOneWidget);
  });

  testWidgets('after a restore, the backup\'s settings are put back once', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    addTearDown(() => TungaColors.use(lightPalette));
    // What a restored backup leaves in its data.
    database.db.execute(
      "INSERT INTO app_settings (key, value) VALUES "
      "('backup.setting.darkMode', 'yes'), "
      "('backup.setting.balancesHidden', 'yes')",
    );
    final themeStore = FakeAppThemeStore();
    final privacy = FakePrivacyStore();

    await tester.pumpWidget(
      TungaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _SetupDone(),
        whatsNew: null,
        appTheme: AppTheme(store: themeStore),
        privacyStore: privacy,
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(themeStore.dark, isTrue);
    expect(privacy.hidden, isTrue);
    expect(restoredSettings(database.db), isEmpty);
  });

  testWidgets('Settings switches dark mode and stays on the same screen', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    addTearDown(() => TungaColors.use(lightPalette));
    final store = FakeAppThemeStore();
    final appTheme = AppTheme(store: store);
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      TungaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _SetupDone(),
        whatsNew: null,
        appTheme: appTheme,
      ),
    );
    // Past the splash screen, which covers the app until it's gone.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Settings'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    Color iconColor() =>
        tester.widget<Icon>(find.byIcon(Icons.dark_mode_outlined)).color!;
    Color background() => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(Scaffold).last,
                matching: find.byType(Material),
              )
              .first,
        )
        .color!;

    expect(iconColor(), lightPalette.primary);
    expect(background(), lightPalette.background);

    await tester.tap(find.text('Dark mode'));
    await tester.pumpAndSettle();

    expect(store.dark, isTrue);
    expect(find.text('Dark mode'), findsOneWidget);
    expect(iconColor(), darkPalette.primary);
    expect(background(), darkPalette.background);
    expect(
      Theme.of(tester.element(find.text('Dark mode'))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('Dark mode'));
    await tester.pumpAndSettle();

    expect(store.dark, isFalse);
    expect(iconColor(), lightPalette.primary);
  });

  testWidgets('every tab opens in dark mode without a problem', (tester) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    addTearDown(() => TungaColors.use(lightPalette));
    final appTheme = AppTheme(store: FakeAppThemeStore()..dark = true);
    await appTheme.load();

    await tester.pumpWidget(
      TungaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _SetupDone(),
        whatsNew: null,
        appTheme: appTheme,
      ),
    );
    await tester.pumpAndSettle();

    for (final label in ['Pay', 'Insights', 'Activity', 'Budgets', 'Home']) {
      await tester.tap(
        find.descendant(
          of: find.byType(TungaNavBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a key problem explains itself and offers no reset', (
    tester,
  ) async {
    await tester.pumpWidget(
      TungaApp(
        appLock: unlockedAppLock(),
        openDatabase: () =>
            Future<Database>.error(const DatabaseKeyException('missing key')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('tunga can\'t open your data'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('newer data asks the person to update', (tester) async {
    await tester.pumpWidget(
      TungaApp(
        appLock: unlockedAppLock(),
        openDatabase: () =>
            Future<Database>.error(const DatabaseOpenException('newer')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Update the app'), findsOneWidget);
  });
}
